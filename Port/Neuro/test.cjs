const assert = require('node:assert/strict')

module.exports = function(flowNeuro, flowImpression, flowTaste) {
  const now = 1766570400
  const item = (id, title, channel = id) => ({ id, title, channel, channelID: channel, published: now - 7200 })
  const rank = (candidates, extra) => JSON.parse(flowNeuro(JSON.stringify({
    now, hour: 10, candidates, history: [], saved: [], following: [], ...extra
  })))
  const food = item('one', 'How to bake the perfect sourdough bread', 'Kitchen')
  const stars = item('two', 'Deep space telescope astronomy and Saturn', 'Observatory')
  const moon = item('three', 'Astronomy moon photography science', 'Observatory')
  const history = Array.from({ length: 8 }, (_, i) => ({
    ...item('play-' + i, 'Telescope astronomy space photography ' + i, 'Stargazer'),
    duration: 1200, fraction: 0.95, played: now - 3600 * i
  }))
  assert.deepEqual(rank([]), [])
  assert.deepEqual(rank([food, food, stars], { history: [stars] }), ['one'])
  assert.deepEqual(rank([stars], { history: [stars] }), [])
  assert.deepEqual(rank([{ id: 'minimal', title: "Lisa's world", channel: '' }]), ['minimal'])
  const fresh = rank([food, stars])
  assert.equal(rank([food, stars], { history })[0], stars.id)
  assert.deepEqual(rank([food, stars]), fresh, 'Profile must reset when history is cleared')
  assert.equal(rank([food, stars], { following: [stars.channelID] })[0], stars.id)
  assert.equal(rank([food, stars], { saved: [moon] })[0], stars.id)
  assert.equal(rank([{ ...stars, published: now - 366 * 86400 }, food])[0], food.id)
  assert.deepEqual(rank([stars, { ...stars, id: 'clone' }, food]), ['two', 'one'])
  assert.deepEqual(rank([stars, moon, food], { history }).slice(0, 2), ['two', 'one'])
  const words = [item('cn', '中國美食和火鍋'), item('jp', '日本語の勉強'), item('hi', 'भारतीय संगीत')]
  assert.deepEqual(rank(words, { history }).sort(), ['cn', 'hi', 'jp'])

  // Flow counts a repeated appearance only after 30 minutes. One sighting
  // hides a card for six hours in a deep pool; two hide it even in a thin one.
  const shown = (showCount, seconds) => ({id: stars.id, showCount, lastShown: now - seconds})
  const count = previous => JSON.parse(flowImpression(JSON.stringify({id: stars.id, now, previous})))
  assert.equal(count(undefined), 1)
  assert.equal(count(shown(1, 1799)), 0)
  assert.equal(count(shown(1, 1800)), 2)
  const deep = [stars, food, ...Array.from({length: 28}, (_, i) => item('nature' + i, 'Nature footage ' + i))]
  assert.ok(!rank(deep, { impressions: [shown(1, 3600)] }).includes(stars.id))
  assert.ok(rank(deep, { impressions: [shown(1, 6 * 3600)] }).includes(stars.id))
  assert.ok(rank([food, stars], { impressions: [shown(1, 60)] }).includes(stars.id))
  assert.deepEqual(rank([food, stars], { impressions: [shown(2, 59 * 3600)] }), [food.id])
  assert.ok(rank([food, stars], { impressions: [shown(2, 60 * 3600)] }).includes(stars.id))
  assert.deepEqual(rank(deep, { seed: 2 }), rank(deep, { seed: 2 }))
  assert.notDeepEqual(rank(deep, { seed: 2 }), rank(deep, { seed: 3 }))
  for (const signal of [{ blockedTopics: ['astronomy'] }, { blockedChannels: ['Observatory'] }, { dismissed: [moon] }]) {
    assert.deepEqual(rank([food, stars, moon], signal), [food.id])
  }
  const oldMark = { ...moon, played: now - 15 * 86400 }
  assert.deepEqual(rank([food, stars, moon], { dismissed: [oldMark] }).sort(), [food.id, stars.id].sort())
  assert.deepEqual(rank([food, stars], { disliked: [stars] }), [food.id])
  assert.equal(rank([food, stars], { preferredTopics: ['astronomy'] })[0], stars.id)
  assert.equal(rank([food, stars], { liked: [moon] })[0], stars.id)
  assert.equal(rank([stars, food], { history, repetitive: [stars] })[0], food.id)
  assert.equal(rank([stars, food], { history, repetitive: [{ ...stars, played: now - 8 * 86400 }] })[0], stars.id)
  assert.equal(rank([{ ...food, duration: 40000 }, stars])[0], stars.id)
  const chart = JSON.parse(flowTaste(JSON.stringify({ now, hour: 10, history })))
  const freshChips = JSON.parse(flowTaste(JSON.stringify({ now, hour: 10, history: [] }))).chips
  assert.deepEqual(freshChips.map(c => c.key), ['all', 'new', 'recent', 'live'])
  assert.equal(chart.chips.at(-1).key, 'watched')
  assert.equal(freshChips.at(-1).ttl, 600)
  assert.equal(chart.persona, 'INITIATE')
  assert.ok(Math.abs(chart.maturity - history.length / 250) < 1e-6)
  for (const axis of [chart.profile, chart.now]) {
    assert.equal(axis.length, 5)
    assert.ok(axis.every(value => value >= 0 && value <= 1))
  }
}
