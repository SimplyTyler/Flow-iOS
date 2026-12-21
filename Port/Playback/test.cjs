// Cases mirror the upstream *PolicyTest.kt fixtures, converted to seconds.
const assert = require('node:assert/strict')

module.exports = function (flowPlayback) {
  const invoke = (action, args) => JSON.parse(flowPlayback(JSON.stringify({ action, ...args })))
  assert.equal(invoke('quality', { height: 1080, fps: 60 }), '1080p60')
  assert.equal(invoke('quality', { height: 2160, fps: 30 }), '2160p')
  assert.equal(invoke('codec', { codec: 'hevc' }), 'HEVC')
  assert.equal(invoke('speed', { speed: 1.5, audio: true, normalMusic: true }), 1)
  assert.equal(invoke('speed', { speed: 1.75, audio: false, normalMusic: true }), 1.75)
  assert.equal(invoke('speed', { speed: 0.75, audio: true, normalMusic: false }), 0.75)
  const start = (position, duration, audio = false) => invoke('start', { position, duration, audio })
  assert.equal(start(0.5, 120), 0)
  assert.equal(start(0.501, 120), 0.501)
  assert.equal(start(120, 240), 120)
  assert.equal(start(98, 100), 0)
  assert.equal(start(38.5, 40), 0)
  assert.equal(start(38.499, 40), 38.499)
  assert.equal(start(14400, 0), 14400)
  assert.equal(start(14401, 0), 0)
  assert.equal(start(90, 599.999, true), 0)
  assert.equal(start(90, 600, true), 90)
  assert.equal(start(90, 0, true), 0)
  assert.equal(start(2700, 2700, true), 0)

  const seek = (position, duration) => invoke('seek', { position, duration })
  assert.equal(seek(1071.741, 1071.703), 1071.703)
  assert.equal(seek(5000, 0), 5000)
  assert.equal(seek(-2.25, 0), 0)
  const rewind = (paused, isLive = false, position = 120, seconds = 10) =>
    invoke('rewind', { position, seconds, paused, isLive })
  assert.equal(rewind(29.999), 120)
  assert.equal(rewind(30), 110)
  assert.equal(rewind(60, true), 120)
  assert.equal(rewind(60, false, 4), 0)
  assert.equal(rewind(60, false, 4.012345, 0), 4.012345)

  const next = (count, current, loop) => invoke('next', { count, current, loop })
  assert.equal(next(4, 2, false), 3)
  assert.equal(next(4, 3, false), null)
  assert.equal(next(4, 3, true), 0)
  assert.equal(next(0, -1, true), null)
  const shuffle = (count, current) => invoke('shuffle', { count, current })
  assert.deepEqual(shuffle(0, -1), [])
  assert.deepEqual(shuffle(3, 4), [0, 1, 2])
  for (let current = 0; current < 5; current++) {
    const order = shuffle(5, current)
    assert.equal(order[0], current)
    assert.deepEqual(order.sort(), [0, 1, 2, 3, 4])
  }

  for (const enabled of [true, false]) {
    for (const active of [true, false]) {
      assert.equal(invoke('background', { enabled, active }), enabled && active)
    }
  }
}
