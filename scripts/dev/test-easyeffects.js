// Check for services/easyEffects.js (reading EasyEffects' command line).
// Run: node scripts/dev/test-easyeffects.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../services/easyEffects.js'), 'utf8').replace('.pragma library', '')
const E = new Function(src + ';return {parse};')()
const a = (c, m) => { if (!c) throw new Error(m) }

// As easyeffects 8.3 prints them.
const presets = 'Output presets:\n1\tBass Boosted\n2\tAdvanced Auto Gain\n3\tGentleDynamics: Feather\n\nInput presets:\n1\tntb_mic\n2\tVoice\n'
const last = 'input: \n\noutput: Advanced Auto Gain\n\n'
let r = E.parse(['2\n', presets, last, '\n1\n', '2\n', ''].join('---\n'))
a(r.available && !r.bypassed, 'running, not bypassed')
a(r.outputPresets.join('|') === 'Bass Boosted|Advanced Auto Gain|GentleDynamics: Feather', 'output presets: ' + r.outputPresets)
a(r.inputPresets.join('|') === 'ntb_mic|Voice', 'input presets apart')
a(r.output === 'Advanced Auto Gain' && r.input === '', 'last loaded: output set, input none')
a(r.audioSharing === true && r.micMonitoring === false, 'toggles')

r = E.parse(['1', 'Output presets:\n\nInput presets:\n', 'input: Voice\noutput: \n', 'Unknown option', '', ''].join('\n---\n'))
a(r.bypassed && r.outputPresets.length === 0 && r.input === 'Voice' && r.output === '', 'bypassed, no output presets')
a(r.audioSharing === null && r.micMonitoring === null, "an older EasyEffects without the toggles: null (hidden)")
a(!E.parse('off\n').available && !E.parse('').available, 'not running')

console.log('easyeffects: ok')
