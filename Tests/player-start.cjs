// SPDX-License-Identifier: GPL-3.0-only
// Exercise the actual inline bridge with a local stand-in for the IFrame API.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')

const file = path.join(__dirname, '..', 'Flow', 'Player', 'YouTubePlayer.swift')
const inline = fs.readFileSync(file, 'utf8').match(/<script>([\s\S]*?)<\/script>/)
assert.ok(inline, 'Missing embedded player bridge')
const id = 'FlowTest001'
const script = new vm.Script(inline[1]
  .replaceAll('\\(speed)', '1')
  .replaceAll('\\(player.videoID)', id), { filename: file })
const PlayerState = { PLAYING: 1, PAUSED: 2, ENDED: 0 }

function fixture() {
  let events
  let attempts = 0
  const messages = []
  const document = { hidden: false, baseURI: 'https://example.invalid/' }
  const target = {
    playVideo() { attempts++ },
    getVideoUrl() { return '/watch?v=' + id },
    getCurrentTime() { return 3 },
    getDuration() { return 30 }
  }
  const page = vm.createContext({
    URL, document,
    YT: { PlayerState, Player: function (_element, options) { events = options.events } },
    window: { webkit: { messageHandlers: { playerEvent: {
      postMessage(message) { messages.push(message) }
    } } } },
    setTimeout() {}, clearTimeout() {}, setInterval() {}, clearInterval() {}
  })
  script.runInContext(page)
  page.onYouTubeIframeAPIReady()
  return {
    document, events, messages,
    ready() { events.onReady({ target }) },
    state(data) { events.onStateChange({ target, data }) },
    start() { return page.playSelection() },
    get attempts() { return attempts }
  }
}

const visible = fixture()
assert.equal(visible.start(), 'cancelled')
visible.ready()
assert.ok(visible.messages.some(event => event.type === 'ready' && event.initial === true))
assert.equal(visible.attempts, 0)
assert.equal(visible.start(), 'sent')
assert.equal(visible.start(), 'cancelled')
visible.state(PlayerState.PLAYING)
visible.state(PlayerState.PAUSED)
assert.equal(visible.start(), 'cancelled')
assert.equal(visible.attempts, 1)

const later = fixture()
later.document.hidden = true
later.ready()
assert.equal(later.start(), 'hidden')
assert.equal(later.start(), 'hidden')
assert.equal(later.attempts, 0)
later.document.hidden = false
assert.equal(later.start(), 'sent')
assert.equal(later.start(), 'cancelled')
assert.equal(later.attempts, 1)

// A manual action or terminal event can arrive while the sheet is appearing.
for (const [name, interrupt] of Object.entries({
  playing: p => p.state(PlayerState.PLAYING),
  paused: p => p.state(PlayerState.PAUSED),
  ended: p => p.state(PlayerState.ENDED),
  blocked: p => p.events.onAutoplayBlocked(),
  failed: p => p.events.onError({ data: 101 })
})) {
  const p = fixture()
  p.ready()
  p.document.hidden = true
  assert.equal(p.start(), 'hidden')
  interrupt(p)
  p.document.hidden = false
  assert.equal(p.start(), 'cancelled', name)
  assert.equal(p.attempts, 0, name)
  if (name === 'blocked') {
    assert.equal(p.messages.at(-1).type, 'blocked')
  } else if (name === 'failed') {
    assert.equal(p.messages.at(-1).type, 'error')
    assert.equal(p.messages.at(-1).code, 101)
  } else {
    assert.ok(p.messages.some(event => event.type === 'interacted'), name)
  }
}
console.log('Player bridge visibility, one-shot playback and cancellation checks passed.')
