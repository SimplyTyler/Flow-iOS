// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Flow's NewPipeSubscriptionCodecTest and PlaylistFileCodecTest.
const assert = require('node:assert/strict')

module.exports = function (flowLibrary) {
  const read = (kind, value) => JSON.parse(flowLibrary(JSON.stringify({
    kind, text: typeof value === 'string' ? value : JSON.stringify(value)
  })))
  const id = 'UCuAXFkgsw1L7xaCfnd5JJOw'
  const url = 'https://www.youtube.com/channel/' + id
  const subs = [
    { service_id: 0, url, name: '  First  ' },
    { url: 'music.youtube.com/channel/' + id + '?si=y', name: 'Duplicate' },
    { url: 'https://m.youtube.com/@Handle?si=x' },
    { url: 'https://www.youtube.com/user/OldName' },
    { url: 'https://youtube.com/c/Custom/videos' },
    { url: 'https://www.youtube.com/@%E6%9D%B1%E4%BA%AC' },
    { service_id: 1, url: url + '/videos' },
    { url: 'https://youtube.com.example.org/channel/' + id },
    { url: 'https://youtube.com/@%ZZ' },
    { url: 'https://youtube.com/channel/short' }
  ]
  assert.deepEqual(read('subscriptions', { subscriptions: subs }), {
    channels: [{ id, name: 'First' }], skipped: 4
  })
  assert.deepEqual(read('subscriptions', { subscriptions: [{ url }] }).channels, [{ id, name: id }])
  assert.deepEqual(read('subscriptions', { subscriptions: [] }).channels, [])
  assert.deepEqual(read('subscriptions', { subscriptions: [{ url, service_id: 2 }] }).channels, [])
  for (const bad of ['', 'not json', {}, { subscriptions: {} }, { subscriptions: [null] },
    { subscriptions: [{ url, service_id: '0' }] }, { subscriptions: [{ url: 32 }] }]) {
    assert.equal(read('subscriptions', bad).error, 'invalid')
  }

  const file = {
    format: 'flow-playlist', version: 1, exportedAt: 1750000000000,
    playlist: { name: '  Live  ', isMusic: true, kind: 'watch_later' },
    videos: [
      { id: 'abc-123_456', title: 'First', channelName: 'Music', channelId: id, publishedAt: 1700000000000 },
      { id: 'invalid' }, { id: 'abc-123_456', title: 'Duplicate' }, { id: 'xyz-123_456', channelId: 'wrong' }
    ]
  }
  assert.deepEqual(read('playlist', file), {
    name: 'Live', description: '', isMusic: true, kind: 'watch_later',
    videos: [
      { id: 'abc-123_456', title: 'First', channel: 'Music', channelID: id, published: 1700000000000 },
      { id: 'xyz-123_456', title: 'xyz-123_456', channel: 'YouTube', channelID: null, published: null }
    ]
  })
  assert.equal(read('playlist', { ...file, version: 2 }).error, 'version')
  for (const bad of ['invalid', {}, { ...file, format: 'foreign' }, { ...file, exportedAt: null },
    { ...file, version: 0.7 }, { ...file, videos: [{ id: 'abc-123_456', durationSeconds: '42' }] },
    { ...file, videos: [{ id: 123 }] }, { ...file, playlist: {} }, { ...file, videos: {} }]) {
    assert.equal(read('playlist', bad).error, 'invalid')
  }
}
