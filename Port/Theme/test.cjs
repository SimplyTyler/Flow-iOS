const assert = require('node:assert/strict')

module.exports = function (flowThemes) {
  const themes = JSON.parse(flowThemes(''))
  assert.equal(themes.length, 26)
  assert.equal(new Set(themes.map(theme => theme.id)).size, themes.length)
  assert.equal(themes[0].id, 'default')
  assert.equal(themes[0].name, 'Flow Default')
  assert.equal(themes[0].dark.primary, '#FF0000')
  assert.equal(themes[0].dark.background, '#0F0F0F')
  assert.equal(themes[0].light.surfaceContainerHigh, '#E3E3E3')
  assert.equal(themes.at(-1).id, 'cream-paper')
  assert.equal(themes.find(t => t.id === 'yin-yang').name, 'Yin & Yang')
  assert.equal(themes.find(t => t.id === 'rose-pine').name, 'Rosé Pine')
  for (const theme of themes) {
    assert.ok(theme.name)
    assert.equal(theme.amoled.background, '#000000')
    assert.equal(theme.amoled.surface, '#080808')
    assert.equal(theme.amoled.primary, theme.dark.primary)
    for (const mode of ['light', 'dark', 'amoled']) {
      assert.equal(Object.keys(theme[mode]).length, 13)
      for (const color of Object.values(theme[mode])) {
        assert.match(color, /^#[0-9A-F]{6}$/)
      }
    }
  }
}
