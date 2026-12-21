const assert = require('node:assert/strict')

module.exports = function (flowSegments, flowBranding) {
  const categories = JSON.parse(flowSegments('{}'))
  assert.ok(categories.categories.includes('music_offtopic'))
  assert.equal(categories.defaults.sponsor, 'SKIP')
  assert.equal(categories.defaults.filler, 'IGNORE')
  assert.deepEqual(categories.actionTypes, ['skip', 'mute', 'full', 'poi'])

  const ranges = [
    { UUID: '1', category: 'intro', segment: [0, 5], actionType: 'skip' },
    { UUID: '2', category: 'sponsor', segment: [4, 7], actionType: 'skip' },
    { UUID: '3', category: 'interaction', segment: [7.04, 10], actionType: 'skip' },
    { UUID: '4', category: 'sponsor', segment: [8, 9], actionType: 'mute' },
    { UUID: '5', category: 'filler', segment: [11, 15], actionType: 'skip' },
    { UUID: '6', category: 'sponsor', segment: [12, 14], actionType: 'mute' },
    { UUID: '7', category: 'poi_highlight', segment: [15, 15], actionType: 'poi' },
    { UUID: '8', category: 'sponsor', segment: [-1, 90], actionType: 'skip' },
    { UUID: '9', category: 'unexpected', segment: [0, 90], actionType: 'skip' }
  ]
  const resolve = (position, handled = [], rewound = false) =>
    JSON.parse(flowSegments(JSON.stringify({ position, segments: ranges, handled, rewound })))
  const opening = resolve(0)
  assert.equal(opening.target, 10)
  assert.deepEqual(opening.handled, ['1', '2', '3', '4'])
  assert.equal(resolve(0.1, opening.handled).target, null)
  assert.equal(resolve(0.1, opening.handled, true).target, 10)
  assert.equal(resolve(9.9, opening.handled, true).target, null)
  assert.equal(resolve(8.5).mute, false)
  assert.equal(resolve(11).target, null)
  assert.equal(resolve(13).mute, true)
  assert.equal(resolve(14).mute, false)
  assert.equal(resolve(15).target, null)
  const custom = (overrides, once = [], handled = []) => JSON.parse(flowSegments(
    JSON.stringify({ position: 0.2, segments: ranges, overrides, once, handled })
  ))
  assert.deepEqual(custom({ intro: 'SKIP_BUTTON' }).manual, { category: 'intro', target: 5 })
  assert.equal(custom({ intro: 'MUTE' }).mute, true)
  assert.equal(custom({ intro: 'DISABLED' }).manual, null)
  assert.equal(custom({ intro: 'DISABLED' }).target, null)
  const first = custom({ intro: 'SKIP_ONCE' })
  assert.deepEqual(first.once, ['1'])
  assert.equal(first.target, 10)
  const repeat = custom({ intro: 'SKIP_ONCE' }, first.once, first.handled)
  assert.equal(repeat.target, null)
  assert.equal(repeat.manual.target, 5)

  const branding = data => JSON.parse(flowBranding(JSON.stringify({
    videoID: 'abc123def45', payload: JSON.stringify(data)
  })))
  const result = branding({
    titles: [{ title: 'Bad', votes: -1 }, { title: '>iPhone review', votes: 0 }],
    thumbnails: [{ timestamp: 3.5, locked: true }, { timestamp: 11, votes: 7 }]
  })
  assert.equal(result.title, 'iPhone review')
  assert.equal(result.thumbnailUrl, 'https://dearrow-thumb.ajay.app/api/v1/getThumbnail?videoID=abc123def45&time=3.5')
  assert.equal(branding({ randomTime: 0.25, videoDuration: 400 }).youTubeFrames, true)
  assert.equal(branding({ titles: [{ original: true }, { title: 'New' }] }).title, null)
  assert.equal(branding({ thumbnails: [{ original: true }] }).youTubeFrames, false)
  checkPlayer(resolve)
}

// Exercise the embedded page with the actual Kotlin decisions and a fake YouTube IFrame API.
function checkPlayer(resolve) {
  const fs = require('node:fs')
  const vm = require('node:vm')
  const path = require('node:path')
  const file = path.join(__dirname, '../../Flow/Player/YouTubePlayer.swift')
  const script = fs.readFileSync(file, 'utf8').match(/<script>([\s\S]*?)<\/script>/)[1]
    .replaceAll('\\(player.videoID)', 'abc123def45')
    .replaceAll('\\(speed)', '1.5')
  let rate = 1
  let events, seconds = 0, mute = false, state, id = 'abc123def45'
  const timers = new Map(), messages = []
  const page = {
    URL, document: { baseURI: 'https://io.github.simplytyler.flow/' },
    setTimeout() {}, clearTimeout() {},
    setInterval(fn, ms) { timers.set(ms, fn); return ms },
    clearInterval(ms) { timers.delete(ms) },
    window: { webkit: { messageHandlers: { playerEvent: { postMessage(m) { messages.push(m) } } } } },
    YT: { Player: function (node, options) { events = options.events }, PlayerState: { PLAYING: 1, PAUSED: 2, ENDED: 0 } }
  }
  const target = {
    getAvailablePlaybackRates: () => [1, 1.5],
    setPlaybackRate(value) { rate = value },
    getVideoUrl: () => 'https://www.youtube.com/watch?v=' + id,
    getCurrentTime: () => seconds,
    getDuration: () => 20,
    getPlayerState: () => state,
    seekTo(to, seek) { assert.ok(seek); seconds = to },
    isMuted: () => mute,
    mute() { mute = true },
    unMute() { mute = false }
  }
  vm.runInNewContext(script, page)
  page.onYouTubeIframeAPIReady()
  events.onReady({target})
  assert.equal(rate, 1.5)
  const change = s => { state = s; events.onStateChange({ target, data: s }) }
  change(1)
  assert.equal(timers.has(250), false)
  page.enableSegments(true)
  const handle = () => {
    const message = messages.at(-1)
    assert.equal(message.type, 'position')
    const hit = resolve(message.seconds)
    page.applyDecision(message.seconds, hit.target, hit.mute)
  }
  handle()
  assert.equal(seconds, 10)
  page.skipManually(12)
  assert.equal(seconds, 12)
  seconds = 13
  timers.get(250)()
  handle()
  assert.equal(mute, true)
  change(2)
  assert.equal(mute, false)
  assert.equal(timers.size, 0)
  mute = true
  change(1)
  timers.get(250)()
  handle()
  page.enableSegments(false)
  assert.equal(mute, true) // Preserve the viewer's own mute.
  assert.equal(timers.has(250), false)
  id = 'different01'
  change(1)
  assert.equal(timers.size, 0)
}
