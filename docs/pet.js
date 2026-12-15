const byId = id => document.getElementById(id)
const scene = byId('pet'), flame = byId('f'), eyes = byId('look')
const quiet = matchMedia('(prefers-reduced-motion: reduce)')
const transform = (id, value) => byId(id).setAttribute('transform', value)
let aimX = 0, aimY = 0, x = 0, y = 0, jump = -2000, previous = 0, frame
const particles = Array.from({length: 16}, (_, i) => {
  const spark = document.createElementNS(scene.namespaceURI, 'circle')
  spark.setAttribute('fill', ['#a68cff','#8fffee','#f3d8ff'][i%3])
  spark.setAttribute('r', 2 + i%4)
  spark.setAttribute('opacity', 0)
  byId('sparks').append(spark)
  return spark
})
function animate(now) {
  if (quiet.matches || document.hidden) return
  const dt = Math.min(0.1,(now-previous)/1000)
  previous = now
  const t = now / 1000, phase = Math.min(1,(now-jump)/860)
  const lift = Math.sin(Math.PI * phase)
  const bob = 10*Math.sin(2.1*t) - 48*lift
  const bend = 14*Math.sin(t*3.2) + 7*Math.sin(t*5.1)
  const sway = 1.6*Math.sin(1.8*t)+lift*8*Math.sin(phase*6.28)
  transform('float', 'translate(0 '+bob+') rotate('+sway+' 250 300)')
  byId('shadow').style.opacity = .68+bob/105
  flame.setAttribute('d',`M255 401C130 406 86 301 ${119-bend*.35} ${208+8*Math.cos(t*4)}Q124 261 151 253C143 155 ${280+bend} 138 ${262+bend} ${43+8*Math.sin(4*t)}C${359+bend} 131 262 173 350 222Q368 206 ${365+bend*.45} ${157+9*Math.cos(3*t)}C460 304 375 397 255 401Z`)
  const follow = 1-Math.exp(-dt*9)
  x += (aimX-x)*follow
  y += (aimY-y)*follow
  eyes.setAttribute('transform',`translate(${x} ${y})`)
  const open = 1 - .94*Math.exp(-Math.pow(((t%4.6)-3.4)*14,2))
  transform('blink',`translate(0 285) scale(1 ${open*(1-.76*lift)}) translate(0 -285)`)
  particles.forEach((spark,i) => {
    const a = Math.PI*2*i/particles.length
    const radius = 110 + 140*phase
    spark.setAttribute('cx',250+Math.cos(a)*radius)
    spark.setAttribute('cy',269+Math.sin(a)*radius*.74 - 70*phase + 38*phase*phase)
    spark.setAttribute('opacity',lift)
  })
  frame = requestAnimationFrame(animate)
}
function reset() {
  cancelAnimationFrame(frame)
  if (!quiet.matches && !document.hidden) frame = requestAnimationFrame(animate)
  else if (quiet.matches) {
    for(const id of ['float','blink','look']) transform(id,'')
    particles.forEach(p=>p.setAttribute('opacity',0))
  }
}
document.addEventListener('pointermove',e=>{
  const b=scene.getBoundingClientRect()
  aimX=20*Math.tanh((e.clientX-b.left-b.width/2)/150)
  aimY=13*Math.tanh((e.clientY-b.top-b.height*.57)/130)
},{passive:true})
document.documentElement.addEventListener('pointerleave',()=>{aimX=aimY=0})
function play(){
  jump=performance.now()
  if(quiet.matches){
    byId('blink').setAttribute('fill','#ffd598')
    setTimeout(()=>byId('blink').setAttribute('fill','#91fff8'),450)
  }
}
scene.addEventListener('click', e => { if (e.detail) scene.blur(); play() })
scene.addEventListener('keydown',e=>{
  if(e.key==='Enter'||e.key===' '){e.preventDefault();play()}
})
document.addEventListener('visibilitychange',reset)
quiet.addEventListener('change',reset)
reset()
