use super::*;
use gpui::{App, prelude::*, *};
use std::{
    ffi::{CStr, c_char},
    process::Command,
    sync::mpsc::{Receiver, channel},
    time::{Duration, Instant},
};
unsafe extern "C" {
    fn launchPet();
    fn activity(sites: i32) -> *const c_char;
    fn setMood(m: i32);
}
const MODELS: [&str; 2] = ["smollm2:135m", "qwen2.5:0.5b"];
type ResultMsg = Result<(String, Option<i8>), String>;
struct Dashboard {
    book: Book,
    page: usize,
    yesterday: bool,
    status: String,
    pending: Option<Receiver<ResultMsg>>,
    last: Instant,
    erase: bool,
}
fn day(back: bool) -> String {
    let d = chrono::Local::now().date_naive();
    (if back { d.pred_opt().unwrap() } else { d }).to_string()
}
fn duration(s: u64) -> String {
    format!("{}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60)
}
fn ollama(model: String, key: Option<String>) -> ResultMsg {
    let (route, body) = if let Some(name) = &key {
        (
            "generate",
            serde_json::json!({"model":model,"stream":false,"prompt":format!("Classify app or website {name:?} for office work. Reply with one word only: WORK, FUN or OTHER."),"options":{"temperature":0,"num_predict":6}}),
        )
    } else {
        ("pull", serde_json::json!({"name":model,"stream":false}))
    };
    let out = Command::new("/usr/bin/curl")
        .args([
            "-q",
            "--noproxy",
            "*",
            "-fsS",
            "--max-time",
            "900",
            "-H",
            "Content-Type: application/json",
            "-d",
            &body.to_string(),
            &format!("http://127.0.0.1:11434/api/{route}"),
        ])
        .output()
        .map_err(|e| e.to_string())?;
    if !out.status.success() {
        return Err("Проверьте, запущен ли Ollama".into());
    }
    let v: serde_json::Value = serde_json::from_slice(&out.stdout).map_err(|e| e.to_string())?;
    if let Some(key) = key {
        let answer = v["response"].as_str().unwrap_or("").trim().to_uppercase();
        Ok((
            key,
            Some(if answer.starts_with("WORK") {
                1
            } else if answer.starts_with("FUN") {
                -1
            } else {
                0
            }),
        ))
    } else if v["status"] == "success" {
        Ok((model, None))
    } else {
        Err("Ошибка загрузки".into())
    }
}
impl Dashboard {
    fn job(&mut self, model: String, key: Option<String>) {
        if self.pending.is_some() {
            return;
        }
        let (tx, rx) = channel();
        self.pending = Some(rx);
        self.status = if key.is_some() {
            "Классификация…"
        } else {
            "Загружаю модель…"
        }
        .into();
        std::thread::spawn(move || {
            let _ = tx.send(ollama(model, key));
        });
    }
    fn save(&mut self) {
        if self.book.save().is_err() {
            self.status = "Не удалось сохранить историю".into()
        }
    }
    fn tick(&mut self) {
        let mut dirty = false;
        if let Some(result) = self.pending.as_ref().and_then(|r| r.try_recv().ok()) {
            self.pending = None;
            self.status.clear();
            match result {
                Ok((key, Some(label))) => {
                    self.book.automatic.insert(key, label);
                    dirty = true
                }
                Ok((model, None)) => {
                    self.book.model = model;
                    self.book.automatic.clear();
                    dirty = true
                }
                Err(e) => self.status = e,
            }
        }
        let elapsed = self.last.elapsed().as_secs();
        self.last = Instant::now();
        let key = if self.book.paused {
            String::new()
        } else {
            unsafe { CStr::from_ptr(activity(self.book.sites as i32)) }
                .to_string_lossy()
                .into_owned()
        };
        let class = self.book.class(&key);
        unsafe { setMood(class as i32) };
        if !key.is_empty() {
            if !self.book.model.is_empty()
                && self.status.is_empty()
                && class == 0
                && !self.book.labels.contains_key(&key)
                && !self.book.automatic.contains_key(&key)
            {
                self.job(self.book.model.clone(), Some(key.clone()))
            }
            self.book.record(day(false), key, elapsed);
            dirty = true;
        }
        if dirty {
            self.save()
        }
    }
}
fn button(
    id: usize,
    title: String,
    f: impl Fn(&mut Dashboard) + 'static,
    cx: &mut Context<Dashboard>,
) -> impl IntoElement {
    div()
        .id(("button", id))
        .cursor_pointer()
        .rounded_lg()
        .bg(rgb(0x292641))
        .px_3()
        .py_2()
        .hover(|s| s.bg(rgb(0x473875)))
        .child(title)
        .on_click(cx.listener(move |this, _, _, cx| {
            f(this);
            if id != 6 {
                this.erase = false
            }
            this.save();
            cx.notify()
        }))
}
impl Render for Dashboard {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let mut rows: Vec<_> = self
            .book
            .days
            .get(&day(self.yesterday))
            .into_iter()
            .flatten()
            .map(|(k, v)| (k.clone(), *v, self.book.class(k)))
            .collect();
        rows.sort_by_key(|r| std::cmp::Reverse(r.1));
        let sum = |label: i8| duration(rows.iter().filter(|r| r.2 == label).map(|r| r.1).sum());
        let row = || div().flex().items_center().justify_between().gap_2();
        let mut view = div()
            .size_full()
            .bg(rgb(0x131222))
            .text_color(rgb(0xf4f2ff))
            .text_sm()
            .p_6()
            .flex()
            .flex_col()
            .gap_3()
            .child(
                row()
                    .child(div().text_2xl().child("✦  Lumo"))
                    .child(button(
                        0,
                        if self.book.paused {
                            "Начать учёт"
                        } else {
                            "Пауза"
                        }
                        .into(),
                        |s| {
                            s.book.paused = !s.book.paused;
                            s.last = Instant::now()
                        },
                        cx,
                    ))
                    .child(button(
                        1,
                        format!(
                            "Домены  {}",
                            if self.book.sites {
                                "вкл"
                            } else {
                                "выкл"
                            }
                        ),
                        |s| s.book.sites = !s.book.sites,
                        cx,
                    )),
            )
            .child(
                row()
                    .child(button(
                        2,
                        if self.yesterday {
                            "Вчера"
                        } else {
                            "Сегодня"
                        }
                        .into(),
                        |s| {
                            s.yesterday = !s.yesterday;
                            s.page = 0
                        },
                        cx,
                    ))
                    .child(
                        div()
                            .text_color(rgb(0x81f9e4))
                            .child(format!("Фокус  {}", sum(1))),
                    )
                    .child(
                        div()
                            .text_color(rgb(0xff9ebd))
                            .child(format!("Отвлечение  {}", sum(-1))),
                    )
                    .child(format!("Прочее  {}", sum(0))),
            );
        let pages = rows.len().div_ceil(7).max(1);
        self.page = self.page.min(pages - 1);
        let mut list = div().flex().flex_col().gap_1().h(px(310.));
        if rows.is_empty() {
            list = list.child("Здесь появится время в активных приложениях.")
        }
        for (i, (key, secs, label)) in rows.into_iter().skip(self.page * 7).take(7).enumerate() {
            let title = match label {
                1 => "Фокус",
                -1 => "Отвлекает",
                _ => "Прочее",
            };
            list = list.child(
                row()
                    .child(div().w(px(280.)).truncate().child(key.clone()))
                    .child(duration(secs))
                    .child(button(
                        20 + i,
                        title.into(),
                        move |s| {
                            s.book.labels.insert(
                                key.clone(),
                                match label {
                                    1 => -1,
                                    -1 => 0,
                                    _ => 1,
                                },
                            );
                        },
                        cx,
                    )),
            );
        }
        view = view
            .child(list)
            .child(
                row()
                    .child(button(
                        3,
                        "←".into(),
                        |s| s.page = s.page.saturating_sub(1),
                        cx,
                    ))
                    .child(format!(
                        "{} / {}   ·   Нажмите категорию, чтобы изменить",
                        self.page + 1,
                        pages
                    ))
                    .child(button(4, "→".into(), |s| s.page += 1, cx)),
            )
            .child(format!(
                "Локальная модель через Ollama   ·   {}",
                if self.book.model.is_empty() {
                    "правила"
                } else {
                    &self.book.model
                }
            ))
            .child(
                row()
                    .child(button(
                        7,
                        "↓ SmolLM2 135M".into(),
                        |s| s.job(MODELS[0].into(), None),
                        cx,
                    ))
                    .child(button(
                        8,
                        "↓ Qwen 0.5B".into(),
                        |s| s.job(MODELS[1].into(), None),
                        cx,
                    ))
                    .child(button(
                        5,
                        "Только правила".into(),
                        |s| {
                            s.pending = None;
                            s.book.model.clear();
                            s.book.automatic.clear();
                            s.status.clear()
                        },
                        cx,
                    )),
            )
            .child(
                row().child(self.status.clone()).child(button(
                    6,
                    if self.erase {
                        "Подтвердить удаление"
                    } else {
                        "Стереть историю"
                    }
                    .into(),
                    |s| {
                        if s.erase {
                            s.book = Book {
                                paused: true,
                                ..Default::default()
                            };
                            s.pending = None;
                            s.status.clear();
                            s.erase = false
                        } else {
                            s.erase = true
                        }
                    },
                    cx,
                )),
            );
        view
    }
}
pub fn run() {
    Application::new().run(|cx: &mut App| {
        let bounds = Bounds::centered(None, size(px(610.), px(714.)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                window_min_size: Some(size(px(610.), px(714.))),
                ..Default::default()
            },
            |_, cx| {
                cx.new(|cx| {
                    cx.spawn(async move |weak, cx| {
                        loop {
                            Timer::after(Duration::from_secs(2)).await;
                            if weak
                                .update(cx, |this: &mut Dashboard, cx| {
                                    this.tick();
                                    cx.notify()
                                })
                                .is_err()
                            {
                                break;
                            }
                        }
                    })
                    .detach();
                    Dashboard {
                        book: Book::load().expect("Unreadable activity.json"),
                        page: 0,
                        yesterday: false,
                        status: String::new(),
                        pending: None,
                        last: Instant::now(),
                        erase: false,
                    }
                })
            },
        )
        .unwrap();
        unsafe { launchPet() }
        cx.on_window_closed(|cx| {
            if cx.windows().is_empty() {
                cx.quit()
            }
        })
        .detach();
        cx.activate(true);
    });
}
