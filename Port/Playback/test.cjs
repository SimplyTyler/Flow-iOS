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

  const startup = (loading, playerID) => invoke('startup', { loading, playerID, requestedID: 'A' })
  assert.equal(startup(true, 'A'), true)
  assert.equal(startup(true, 'B'), false)
  assert.equal(startup(false, 'A'), false)
  assert.equal(startup(true, undefined), false)

  const load = (playerID, globalID, prepared) => invoke('load', { requestedID: 'A', playerID, globalID, prepared })
  assert.equal(load('A', 'A', false), 'COMMIT')
  assert.equal(load('A', 'A', true), 'SKIP_ALREADY_PREPARED')
  assert.equal(load('B', 'A', false), 'SKIP_STALE_REQUEST')
  assert.equal(load('A', 'B', true), 'SKIP_STALE_REQUEST')
  assert.equal(load('A', null, true), 'SKIP_STALE_REQUEST')

  const liveQuality = overrides => invoke('liveQuality', {
    videoID: 'A', pickID: 'A', pickHeight: 144, height: 720, portrait: false, ...overrides
  })
  const unlimited = 2147483647
  assert.deepEqual(liveQuality({}), { height: 144, width: unlimited, maxHeight: 144 })
  assert.deepEqual(liveQuality({ videoID: 'B', portrait: true }),
    { height: 720, width: 720, maxHeight: unlimited })
  const offered = [360, 720, 480]
  assert.equal(liveQuality({ offered, pickHeight: 500 }).height, 480)
  assert.equal(liveQuality({ offered }).height, 360)
  assert.equal(liveQuality({ offered: [] }).height, 144)
  assert.equal(liveQuality({ pickID: undefined, pickHeight: undefined }).height, 720)
  assert.deepEqual(liveQuality({ offered, pickHeight: 0 }), { height: 0, width: 0, maxHeight: 0 })

  const liveEdge = (position, duration = 100) => invoke('liveEdge', { position, duration })
  assert.deepEqual(liveEdge(80), { atEdge: true, behind: 20 })
  assert.deepEqual(liveEdge(79.999), { atEdge: false, behind: 20.001 })
  assert.deepEqual(liveEdge(100.001), { atEdge: true, behind: 0 })
  assert.deepEqual(liveEdge(0, 0), { atEdge: true, behind: 0 })

  const failure = overrides => invoke('musicFailure', {
    ids: ['current', 'next'], errorIndex: 1, current: 0, position: 5.125, failures: [true], ...overrides
  })
  assert.deepEqual(failure({}), { index: 1, mediaID: 'next', position: 0, skip: true })
  assert.deepEqual(failure({ errorIndex: -1 }), { index: 0, mediaID: 'current', position: 5.125, skip: true })
  assert.equal(failure({ ids: [] }), null)
  assert.equal(failure({ current: 2, errorIndex: 3 }), null)
  assert.equal(failure({ errorIndex: 0, position: -1 }).position, 0)
  assert.equal(failure({ failures: [true, true] }).skip, false)
  const ids = ['a', 'b', 'c', 'd', 'e']
  assert.equal(failure({ ids, failures: [false, true, false] }).skip, true)
  assert.equal(failure({ ids, failures: [false, true, false, false] }).skip, false)
  assert.equal(failure({}).skip, true) // New session, no inherited failure counter.

  const now = 1770000000.125
  const bandwidth = overrides => invoke('bandwidth', { network: 2, now, seeds: '', ...overrides })
  const saved = bandwidth({ bps: 2500000 })
  assert.deepEqual(saved, { bps: 2500000, seeds: '2:2500000:1770000000125' })
  const { seeds } = saved
  assert.equal(bandwidth({ seeds, now: now + 3600 }).bps, 2500000)
  assert.equal(bandwidth({ seeds, now: now + 3600.001 }).bps, 0)
  assert.equal(bandwidth({ seeds, now: now - 0.001 }).bps, 0)
  assert.deepEqual(bandwidth({ seeds, bps: 99999 }), saved)
  assert.deepEqual(bandwidth({ network: 0, bps: 500000 }), { seeds: '', bps: 0 })
  assert.equal(bandwidth({ seeds, network: 3 }).bps, 0)
  const second = bandwidth({ seeds, network: 3, bps: 100000 })
  assert.equal(second.bps, 100000)
  assert.equal(bandwidth({ seeds: second.seeds }).bps, saved.bps)
  assert.deepEqual(bandwidth({ seeds: 'corrupt' }), { seeds: '', bps: 0 })
}
