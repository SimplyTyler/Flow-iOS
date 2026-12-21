const assert = require('node:assert/strict')

module.exports = function (flowSearch) {
  const run = (action, args) => JSON.parse(flowSearch(JSON.stringify({ action, ...args })))
  const params = args => run('params', args)
  // Wire examples from the Flow Android Client's YouTubeSearchParamsTest.
  assert.equal(params({}), null)
  assert.equal(params({exact: true}), 'QgIIAQ%3D%3D')
  assert.equal(params({content: 'VIDEOS'}), 'EgIQAQ%3D%3D')
  assert.equal(params({content: 'VIDEOS', exact: true}), 'EgIQAUICCAE%3D')
  assert.equal(params({content: 'SHORTS'}), 'EgIQCQ%3D%3D')
  assert.equal(params({content: 'LIVE'}), 'EgQQAUAB')
  assert.equal(params({content: 'CHANNELS', date: 'TODAY'}), 'EgIQAg%3D%3D')
  assert.equal(params({duration: 'UNDER_3_MINUTES'}), 'EgIYBA%3D%3D')
  assert.equal(params({duration: 'THREE_TO_20_MINUTES'}), 'EgIYBQ%3D%3D')
  assert.equal(params({date: 'THIS_WEEK'}), 'EgIIAw%3D%3D')
  assert.equal(params({date: 'THIS_MONTH'}), 'EgIIBA%3D%3D')
  assert.equal(params({features: ['SUBTITLES']}), 'EgIoAQ%3D%3D')
  assert.equal(params({features: ['HDR']}), 'EgPIAQE%3D')
  assert.equal(params({sort: 'VIEW_COUNT'}), 'CAM%3D')
  assert.equal(params({sort: 'VIEW_COUNT', content: 'VIDEOS', duration: 'OVER_20_MINUTES', date: 'THIS_YEAR'}), 'CAMSBggFEAEYAg%3D%3D')
  const history = ['World News', 'News live', 'Nasa']
  assert.deepEqual(run('record', {history, query: '  NASA  '}), ['NASA', 'World News', 'News live'])
  assert.deepEqual(run('record', {history, query: '   '}), history)
  assert.deepEqual(run('recent', {history, query: 'News'}), ['News live', 'World News'])
  const list = Array.from({length: 50}, (_, i) => 'test ' + i)
  assert.equal(run('record', {history: list, query: 'next'}).length, 50)
  assert.equal(run('recent', {history: list}).length, 8)
  assert.equal(run('recent', {history: list, showAll: true}).length, 50)
  assert.deepEqual(run('suggestions', {history, items: ['NEWS   live', 'NASA', 'news today']}), ['news today'])
  assert.deepEqual(run('local', {items: ['Café in Lisbon on a TRAM', 'A café', '音楽'], query: 'tram cafe'}), [0])
  assert.deepEqual(run('local', {items: ['映画 予告編', '映画', '音楽'], query: '予告編 映画'}), [0])
  const entries = [
    {id: 'feeds', title: 'Feeds', group: 'Watching', keywords: ['music history']},
    {id: 'privacy', title: 'History & privacy', group: 'Your data', keywords: ['search']},
    {id: 'music', title: 'Music', group: 'Watching', summary: 'History, café'}
  ]
  const settings = query => run('settings', {query, entries})
  assert.deepEqual(settings('hist'), ['privacy', 'feeds', 'music'])
  assert.deepEqual(settings('watching...cafe'), ['music'])
  assert.deepEqual(settings('search-privacy'), ['privacy'])
  assert.deepEqual(settings('   '), [])
  assert.deepEqual(settings('privacy impossible'), [])
}
