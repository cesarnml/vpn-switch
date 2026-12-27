// The hero demo: three buttons that behave like the app. It never touches a real VPN.
// Without this script the page shows NordVPN on, and nothing is missing.
const hero = document.getElementById('demo')
const keys = Object.fromEntries([...hero.querySelectorAll('.bank button')].map(key => [key.dataset.pick, key]))
const rows = [...hero.querySelectorAll('.menu [data-pick]')]
const icon = hero.querySelector('.here use')
const state = hero.querySelector('.state')
const spoken = hero.querySelector('[role=status]')
const still = matchMedia('(prefers-reduced-motion: reduce)')
const looks = {
  nord: ['lock', 'NordVPN is on', 'Switching to NordVPN…'],
  tailscale: ['nodes', 'Tailscale is on', 'Switching to Tailscale…'],
  off: ['slash', 'No VPN is on', 'Turning both off…'],
}
let on = 'nord', target = 'nord', timers = [], picked = false, hint, nudges = []

const push = (name, down) => keys[name].setAttribute('aria-pressed', down)
function show(symbol, line, checked) {
  icon.setAttribute('href', '#' + symbol)
  state.textContent = line
  rows.forEach(row => row.classList.toggle('on', row.dataset.pick === checked))
}
function settle(pick) {
  on = target = pick
  hero.dataset.on = pick
  hero.classList.remove('busy')
  for (const name in keys) push(name, name === pick)
  show(looks[pick][0], looks[pick][1], pick)
  if (picked) spoken.textContent = looks[pick][1]
  if (picked && hint !== 'too' && hint !== 'done') suggest('too')
}

// The notes: "Go on, push one" by the buttons, then "The menu works too" by the menu, then neither.
function suggest(name) {
  hint = name
  hero.classList.toggle('hint-push', name === 'push')
  hero.classList.toggle('hint-too', name === 'too')
}
// The class comes off by itself when the animation is over, so it can play again.
function play(element, name) {
  element.classList.add(name)
  element.addEventListener('animationend', () => element.classList.remove(name), { once: true })
}

function choose(pick) {
  timers.forEach(clearTimeout)
  timers = []
  if (still.matches) return settle(pick)
  // The button goes in, the old one pops out, and the icon shows two arrows until it settles, like the app.
  const old = on
  target = pick
  hero.classList.add('busy')
  show('arrows', looks[pick][2])
  for (const name in keys) push(name, name === pick || name === old)
  play(rows.find(row => row.dataset.pick === pick), 'flash')
  timers = [
    setTimeout(() => { for (const name in keys) push(name, name === pick); hero.dataset.on = pick }, 260),
    setTimeout(() => settle(pick), 1100),
  ]
}

function pick(name) {
  clearTimeout(intro)
  if (name === target) return
  picked = true
  nudges.forEach(clearTimeout)
  hero.classList.remove('hint-push')
  spoken.textContent = looks[name][2]
  choose(name)
}
for (const name in keys) keys[name].addEventListener('click', () => pick(name))
// The real menu is grayed out while it switches.
for (const row of rows) row.addEventListener('click', () => {
  if (hero.classList.contains('busy')) return
  suggest('done')
  pick(row.dataset.pick)
})

let intro
// One switch on arrival, so it's clear the buttons move. It starts on Tailscale and ends where the page is drawn.
if (!still.matches) {
  settle('tailscale')
  intro = setTimeout(() => {
    choose('nord')
    // The first note comes once that has settled, and then two nudges. A push cancels what's left.
    nudges = [setTimeout(() => suggest('push'), 1300), ...[5300, 10300].map(ms => setTimeout(() => play(keys.tailscale, 'nudge'), ms))]
  }, 1200)
} else {
  settle('nord')
  suggest('push')
}

const copy = document.querySelector('.copy')
copy.addEventListener('click', async () => {
  let said = 'Copied'
  try { await navigator.clipboard.writeText(document.querySelector('.cmd code').innerText.trim()) }
  catch { getSelection().selectAllChildren(document.querySelector('.cmd code')); said = 'Now copy it' }
  copy.textContent = said
  setTimeout(() => { copy.textContent = 'Copy' }, 2000)
})
