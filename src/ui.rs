use super::*;
use gpui::{App, prelude::*, *};
use std::{
    ffi::{CStr, c_char},
    sync::atomic::Ordering::SeqCst,
    sync::mpsc::{Receiver, channel},
    time::{Duration, Instant},
};
unsafe extern "C" {
    fn launchPet();
    fn openChat();
    fn setChatModel(index: i32);
    fn interact(kind: i32);
    fn setHome(enabled: i32);
    fn hideDashboard();
    fn showDashboard();
    fn isSleeping() -> i32;
    fn loginState() -> i32;
    fn toggleLogin() -> i32;
    fn activity(sites: i32) -> *const c_char;
    fn setMood(m: i32);
}
use crate::model::MODELS;
fn sync_model(model: &str) {
    let index = MODELS
        .iter()
        .position(|m| *m == model)
        .map_or(0, |i| i as i32 + 1);
    unsafe { setChatModel(index) }
}
type ResultMsg = Result<(String, Option<i8>), String>;
struct Dashboard {
    book: Book,
    tab: usize,
    page: usize,
    yesterday: bool,
    status: String,
    downloading: bool,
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
fn model_job(model: String, key: Option<String>, ticket: usize) -> ResultMsg {
    let i = MODELS
        .iter()
        .position(|&m| m == model)
        .ok_or("Выберите модель ONNX")?;
    if let Some(key) = key {
        let label = model::classify(i, &key)
            .map_err(|_| "Проверьте модель. Нажмите для повторной загрузки.")?;
        Ok((key, Some(label)))
    } else {
        model::install(i, ticket)?;
        Ok((model, None))
    }
}
fn model_label(i: usize) -> String {
    if model::installed(MODELS[i]) {
        format!("✓ {}", MODELS[i])
    } else {
        ["↓ Smol · 139 МБ", "↓ Qwen · 519 МБ"][i].into()
    }
}
impl Dashboard {
    fn job(&mut self, model: String, key: Option<String>) {
        if self.pending.is_some() && (key.is_some() || self.downloading) {
            return;
        }
        self.downloading = key.is_none();
        let ticket = model::DOWNLOAD_ID.load(SeqCst);
        if self.downloading {
            model::PROGRESS.store(0, SeqCst);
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
            let _ = tx.send(model_job(model, key, ticket));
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
            self.downloading = false;
            self.pending = None;
            self.status.clear();
            match result {
                Ok((key, Some(label))) => {
                    self.book.automatic.insert(key, label);
                    dirty = true
                }
                Ok((model, None)) => {
                    sync_model(&model);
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
        .rounded_full()
        .bg(rgb(0x282437))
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
const MINT: u32 = 0x84efd9;
const ROSE: u32 = 0xff9ab2;
const LILAC: u32 = 0xbda4fa;
fn row() -> Div {
    div().flex().items_center().justify_between().gap_2()
}
fn col() -> Div {
    div().flex().flex_col()
}
fn soft(text: impl Into<SharedString>) -> Div {
    div().text_color(rgb(0xa9a5bc)).text_xs().child(text.into())
}
fn pet(kind: i32) {
    unsafe { interact(kind) }
}
fn game_tile(
    kind: i32,
    title: &'static str,
    sub: &'static str,
    tint: u32,
    cx: &mut Context<Dashboard>,
) -> impl IntoElement {
    col()
        .id(("play", kind as usize))
        .cursor_pointer()
        .flex_1()
        .gap_2()
        .rounded_xl()
        .border_1()
        .border_color(rgba(0xffffff10))
        .bg(linear_gradient(
            135.,
            linear_color_stop(rgb(if kind == 4 { 0x302747 } else { 0x1a3338 }), 0.),
            linear_color_stop(rgb(0x201e30), 1.),
        ))
        .p_4()
        .hover(|s| s.border_color(rgb(tint)))
        .child(
            row()
                .text_color(rgb(tint))
                .text_lg()
                .child(if kind == 4 { "✧   ·  ✦" } else { "ϟ" })
                .child("↗"),
        )
        .child(div().text_base().child(title))
        .child(soft(sub))
        .on_click(cx.listener(move |_, _, _, _| pet(kind)))
}
impl Dashboard {
    fn companion(&self, cx: &mut Context<Self>) -> Div {
        let mut sky = col()
            .relative()
            .w_full()
            .h(px(226.))
            .items_center()
            .justify_center();
        for (d, c) in [(222., 0x201c33), (182., 0x292040), (144., 0x35245b)] {
            sky = sky.child(div().absolute().size(px(d)).rounded_full().bg(rgb(c)));
        }
        for (x, y, glyph) in [
            (-144., -38., "✧"),
            (127., -71., "·"),
            (140., 20., "✦"),
            (-112., 64., "·"),
            (104., 67., "✧"),
            (-105., -79., "·"),
        ] {
            sky = sky.child(
                div()
                    .absolute()
                    .ml(px(x * 2.))
                    .mt(px(y * 2.))
                    .text_color(rgb(LILAC))
                    .child(glyph),
            );
        }
        let asleep = unsafe { isSleeping() != 0 };
        col()
            .gap_3()
            .child(sky)
            .child(
                col()
                    .items_center()
                    .gap_1()
                    .child(
                        div()
                            .text_xl()
                            .child(if asleep { "Тихий час" } else { "Lumo" }),
                    )
                    .child(soft(if asleep {
                        "Нажмите на огонёк, чтобы разбудить"
                    } else {
                        "Проведите курсором по огоньку, чтобы погладить"
                    })),
            )
            .child(
                row()
                    .justify_center()
                    .gap_2()
                    .when(!self.book.model.is_empty(), |r| {
                        r.child(button(14, "Чат".into(), |_| unsafe { openChat() }, cx))
                    })
                    .child(button(11, "✦  Искра".into(), |_| pet(1), cx))
                    .child(button(12, "♫  Танец".into(), |_| pet(2), cx))
                    .child(button(
                        13,
                        if asleep {
                            "☀  Подъём"
                        } else {
                            "☾  Сон"
                        }
                        .into(),
                        move |_| pet(if asleep { 7 } else { 3 }),
                        cx,
                    )),
            )
            .child(
                row()
                    .mt_3()
                    .child("Игры")
                    .child(soft("Правый клик для выхода")),
            )
            .child(
                row()
                    .gap_3()
                    .child(game_tile(4, "Догонялки", "8 поимок за 20 с", LILAC, cx))
                    .child(game_tile(5, "Сигнал", "Ждите вспышку", MINT, cx)),
            )
    }
    fn journal(&mut self, cx: &mut Context<Self>) -> Div {
        let mut rows: Vec<_> = self
            .book
            .days
            .get(&day(self.yesterday))
            .into_iter()
            .flatten()
            .map(|(k, v)| (k.clone(), *v, self.book.class(k)))
            .collect();
        rows.sort_by_key(|r| std::cmp::Reverse(r.1));
        let total = rows.iter().map(|r| r.1).sum::<u64>();
        let mut bar = div()
            .flex()
            .w_full()
            .h(px(8.))
            .rounded_full()
            .overflow_hidden()
            .bg(rgb(0x302c42));
        let mut legend = row();
        for (class, name, color) in [
            (1, "Фокус", MINT),
            (-1, "Отвлечения", ROSE),
            (0, "Прочее", LILAC),
        ] {
            let n = rows
                .iter()
                .filter(|r| r.2 == class)
                .map(|r| r.1)
                .sum::<u64>();
            bar = bar.child(
                div()
                    .h_full()
                    .w(relative(n as f32 / total.max(1) as f32))
                    .bg(rgb(color)),
            );
            legend = legend.child(
                col()
                    .gap_1()
                    .child(soft(name))
                    .child(div().text_color(rgb(color)).child(duration(n))),
            );
        }
        let pages = rows.len().div_ceil(5).max(1);
        self.page = self.page.min(pages - 1);
        let mut list = col().gap_1().h(px(229.));
        if rows.is_empty() {
            list = list
                .justify_center()
                .items_center()
                .child(soft("За этот день пока нет активности"))
        }
        for (i, (key, secs, label)) in rows.into_iter().skip(self.page * 5).take(5).enumerate() {
            let (title, color) = match label {
                1 => ("Фокус", MINT),
                -1 => ("Отвлекает", ROSE),
                _ => ("Прочее", LILAC),
            };
            list = list.child(
                row()
                    .h(px(41.))
                    .child(div().flex_1().truncate().child(key.clone()))
                    .child(soft(duration(secs)))
                    .child(
                        div()
                            .w(px(109.))
                            .text_center()
                            .text_xs()
                            .text_color(rgb(color))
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
                    ),
            );
        }
        let mut view = col()
            .gap_4()
            .pt_5()
            .child(
                row()
                    .child(div().text_2xl().child(duration(total)))
                    .child(button(
                        2,
                        if self.yesterday {
                            "Вчера  ⇄"
                        } else {
                            "Сегодня  ⇄"
                        }
                        .into(),
                        |s| {
                            s.yesterday = !s.yesterday;
                            s.page = 0
                        },
                        cx,
                    )),
            )
            .child(bar)
            .child(legend)
            .child(
                row()
                    .mt_3()
                    .child("Активность")
                    .child(soft("Нажмите на категорию для смены")),
            )
            .child(list);
        if pages > 1 {
            view = view.child(
                row()
                    .child(button(
                        3,
                        "←".into(),
                        |s| s.page = s.page.saturating_sub(1),
                        cx,
                    ))
                    .child(soft(format!("{} / {}", self.page + 1, pages)))
                    .child(button(4, "→".into(), |s| s.page += 1, cx)),
            )
        }
        view
    }
    fn settings(&self, cx: &mut Context<Self>) -> Div {
        let login = unsafe { loginState() };
        col()
            .gap_3()
            .pt_5()
            .child(
                row().child("Запускать при входе").child(button(
                    9,
                    match login {
                        1 => "Вкл",
                        2 => "Разрешить в macOS",
                        _ => "Выкл",
                    }
                    .into(),
                    |s| {
                        s.status = if unsafe { toggleLogin() } == 0 {
                            "Проверьте «Объекты входа» в macOS".into()
                        } else {
                            String::new()
                        }
                    },
                    cx,
                )),
            )
            .child(
                row().child("Учёт времени").child(button(
                    0,
                    if self.book.paused {
                        "Продолжить"
                    } else {
                        "Пауза"
                    }
                    .into(),
                    |s| {
                        s.book.paused = !s.book.paused;
                        s.last = Instant::now()
                    },
                    cx,
                )),
            )
            .child(
                row().child("Домены сайтов").child(button(
                    1,
                    if self.book.sites {
                        "Вкл"
                    } else {
                        "Выкл"
                    }
                    .into(),
                    |s| s.book.sites = !s.book.sites,
                    cx,
                )),
            )
            .child(soft("При закрытии окна огонёк остаётся в строке меню."))
            .child(div().mt_4().child("Чат и категории"))
            .child(soft(format!(
                "ONNX на Mac   ·   {}",
                if self.book.model.is_empty() {
                    "Правила"
                } else {
                    &self.book.model
                }
            )))
            .child(
                row()
                    .text_xs()
                    .child(button(
                        7,
                        model_label(0),
                        |s| s.job(MODELS[0].into(), None),
                        cx,
                    ))
                    .child(button(
                        8,
                        model_label(1),
                        |s| s.job(MODELS[1].into(), None),
                        cx,
                    ))
                    .child(button(
                        5,
                        "Правила".into(),
                        |s| {
                            s.downloading = false;
                            model::DOWNLOAD_ID.fetch_add(1, SeqCst);
                            s.pending = None;
                            sync_model("");
                            s.book.model.clear();
                            s.book.automatic.clear();
                            s.status.clear()
                        },
                        cx,
                    )),
            )
            .child(if self.downloading {
                let n = model::PROGRESS.load(SeqCst);
                row()
                    .child(soft(if n == 100 {
                        "Запускаю ONNX…".to_string()
                    } else {
                        format!("Загрузка и проверка   {n}%")
                    }))
                    .child(button(
                        31,
                        "Отмена".into(),
                        |s| {
                            model::DOWNLOAD_ID.fetch_add(1, SeqCst);
                            s.pending = None;
                            s.downloading = false;
                            s.status.clear()
                        },
                        cx,
                    ))
            } else {
                row().child(soft(self.status.clone()))
            })
            .child(
                row().mt_4().child("Данные на Mac").child(
                    div().text_color(rgb(ROSE)).child(button(
                        6,
                        if self.erase {
                            "Подтвердить"
                        } else {
                            "Стереть историю"
                        }
                        .into(),
                        |s| {
                            if s.erase {
                                sync_model("");
                                s.book = Book {
                                    paused: true,
                                    ..Default::default()
                                };
                                s.downloading = false;
                                model::DOWNLOAD_ID.fetch_add(1, SeqCst);
                                s.pending = None;
                                s.status.clear();
                                s.erase = false
                            } else {
                                s.erase = true
                            }
                        },
                        cx,
                    )),
                ),
            )
    }
}
impl Render for Dashboard {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let mut tabs = row()
            .justify_center()
            .gap_1()
            .rounded_full()
            .bg(rgb(0x211f30))
            .p_1();
        for (i, title) in ["Огонёк", "Время", "Настройки"].into_iter().enumerate()
        {
            let active = self.tab == i;
            tabs = tabs.child(
                div()
                    .id(("tab", i))
                    .cursor_pointer()
                    .flex_1()
                    .text_center()
                    .py_2()
                    .rounded_full()
                    .text_color(rgb(if active { 0x17132a } else { 0xbdb8cf }))
                    .bg(rgb(if active { 0xd9cbff } else { 0x211f30 }))
                    .hover(move |s| if active { s } else { s.bg(rgb(0x322c43)) })
                    .child(title)
                    .on_click(cx.listener(move |s, _, _, cx| {
                        s.tab = i;
                        s.erase = false;
                        unsafe { setHome((i == 0) as i32) };
                        cx.notify()
                    })),
            );
        }
        let content = match self.tab {
            0 => self.companion(cx),
            1 => self.journal(cx),
            _ => self.settings(cx),
        };
        col()
            .size_full()
            .bg(linear_gradient(
                160.,
                linear_color_stop(rgb(0x181626), 0.),
                linear_color_stop(rgb(0x100f19), 1.),
            ))
            .text_color(rgb(0xf7f4ff))
            .text_sm()
            .px_6()
            .pt_4()
            .child(tabs)
            .child(content)
    }
}
pub fn run() {
    let app = Application::new();
    app.on_reopen(|_| unsafe { showDashboard() });
    app.run(|cx: &mut App| {
        let bounds = Bounds::centered(None, size(px(448.), px(618.)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                window_min_size: Some(size(px(448.), px(618.))),
                ..Default::default()
            },
            |window, cx| {
                window.on_window_should_close(cx, |_, _| {
                    unsafe { hideDashboard() };
                    false
                });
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
                    let mut book = Book::load().expect("Unreadable activity.json");
                    if !model::installed(&book.model) {
                        book.model.clear();
                        book.automatic.clear();
                    }
                    sync_model(&book.model);
                    Dashboard {
                        book,
                        tab: 0,
                        page: 0,
                        yesterday: false,
                        status: String::new(),
                        downloading: false,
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
