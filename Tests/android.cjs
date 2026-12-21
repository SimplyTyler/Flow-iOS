const fs = require('node:fs')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const [, , file, ...modules] = process.argv
const core = vm.runInNewContext(fs.readFileSync(file, 'utf8') + '\n;AndroidFlow', {})
const exportsByModule = {
  Neuro: ['flowNeuro', 'flowImpression', 'flowTaste'],
  Music: ['flowMusic'],
  Theme: ['flowThemes'],
  Library: ['flowLibrary'],
  Shorts: ['flowShorts'],
  Playback: ['flowPlayback'],
  Search: ['flowSearch'],
  Player: ['flowSegments', 'flowBranding']
}
for (const name of modules) {
  const funcs = exportsByModule[name].map(key => {
    assert.equal(typeof core[key], 'function', 'Missing export ' + key)
    return core[key]
  })
  require('../Port/' + name + '/test.cjs')(...funcs)
  console.log(name + ' Kotlin tests passed')
}
