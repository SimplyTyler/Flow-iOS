const assert = require('node:assert/strict')

module.exports = function (flowMusic) {
  const now = 1797700000
  const song = (id, channel, age = 30) => ({
    id, title: id, channel, channelID: 'UC' + channel, played: now - age, fraction: 0.9
  })
  const a = song('a', 'Aria')
  const b = song('b', 'Beat')
  const c = song('c', 'Beat')
  const d = song('d', 'Beat')
  const rank = options => JSON.parse(flowMusic(JSON.stringify({
    now, candidates: [a, b, c, d], history: [], saved: [], ...options
  })))

  assert.deepEqual(rank({ candidates: [] }), [])
  assert.deepEqual(rank({}), ['a', 'b', 'c', 'd'])
  assert.deepEqual(rank({ history: [{ ...c, fraction: 0.14 }] }), ['a', 'b', 'c', 'd'])
  assert.deepEqual(rank({ history: [{ ...c, channelID: null }] }), ['c', 'b', 'a', 'd'])
  assert.deepEqual(rank({ surface: 'radio', history: [c] }), ['c', 'a', 'b', 'd'])
  assert.deepEqual(rank({ surface: 'discover', history: [c] })[0], 'a')
  assert.equal(rank({ saved: [d] })[0], 'b')
  assert.deepEqual(rank({ surface: 'on_repeat', saved: [d] }), [])
  assert.deepEqual(rank({ surface: 'on_repeat', history: [{ ...d, fraction: 0.5 }] }), ['d'])
  assert.deepEqual(rank({ surface: 'on_repeat', history: [{ ...d, fraction: 0.49 }] }), [])
  assert.deepEqual(rank({ surface: 'time_of_day', history: [b, b] }), ['b'])
  assert.deepEqual(rank({ surface: 'rediscover', history: [b, c, d].map(t =>
    ({ ...t, played: now - 25 * 86400 })) }).length, 1)
  assert.deepEqual(rank({ surface: 'daily_mix', history: [a, song('b', 'Beat', 2000)] }), [])
  assert.deepEqual(rank({ surface: 'daily_mix', history: [a, b] }).sort(), ['a', 'b'])
  assert.deepEqual(rank({ history: [] }), ['a', 'b', 'c', 'd'])
}
