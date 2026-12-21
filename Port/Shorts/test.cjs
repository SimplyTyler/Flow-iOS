const assert = require('node:assert/strict')

module.exports = function (flowShorts) {
  const order = (items, seed) => JSON.parse(flowShorts(JSON.stringify({ items, seed })))
  const items = ['a', 'a', 'a', 'a', 'a', 'b', 'b', 'b', undefined, null]
    .map((channelID, index) => ({ id: String(index), channelID }))
  assert.deepEqual(order([]), [])
  assert.deepEqual(order(items), ['0', '1', '5', '6', '8', '9', '2', '3', '7', '4'])
  assert.deepEqual(order(items, '7'), ['7', '0', '1', '5', '6', '8', '9', '2', '3', '4'])
  assert.deepEqual(order([items[0], items[1], items[0]], '0'), ['0', '1'])
  assert.deepEqual(order([], 'external'), ['external'])
}
