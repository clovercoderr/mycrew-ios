// Builds the parts of the bots' ghost faces from Kiro Crew's own source, and faces to test against.
//
//     node tools/ghosts.mjs <checkout of the Kiro Crew source> <static/dist/assets of an installed Kiro Crew>
//
// The parts go to MyCrew/Assets.xcassets/CrewArt/Faces, the expected faces to CrewKitTests/faces.json.
// Art and numbers are from Kiro Crew (Apache 2.0) and DiceBear (MIT), see NOTICE and THIRD-PARTY.md.
import { execFileSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const [source, bundle] = process.argv.slice(2)
if (!source || !bundle) throw new Error('usage: node tools/ghosts.mjs <source> <assets>')
const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const show = (path) => execFileSync('git', ['-C', source, 'show', `HEAD:website/src/${path}`], { encoding: 'utf8' })

const work = mkdtempSync(join(tmpdir(), 'ghosts-'))
const mark = show('assets/kiro-ghost-mark.svg')
writeFileSync(join(work, 'ghost.ts'), show('lib/kiroGhostAvatar.ts').replace(/import markSvg from .*/, `const markSvg = ${JSON.stringify(mark)}`))
const ghost = await import(join(work, 'ghost.ts'))

const folder = join(root, 'MyCrew/Assets.xcassets/CrewArt/Faces')
rmSync(folder, { recursive: true, force: true })
const contents = (value) => JSON.stringify({ info: { author: 'xcode', version: 1 }, ...value }, null, 2) + '\n'
mkdirSync(folder, { recursive: true })
writeFileSync(join(folder, 'Contents.json'), contents({}))

function part(name, body, size = 1200) {
  if (!body) return
  const target = join(folder, `face-${name}.imageset`)
  mkdirSync(target)
  writeFileSync(join(target, `${name}.svg`), `<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 ${size} ${size}">${body}</svg>\n`)
  writeFileSync(join(target, 'Contents.json'), contents({ images: [{ filename: `${name}.svg`, idiom: 'universal' }], properties: { 'preserves-vector-representation': true } }))
}

const still = { eyes: '', brows: '', mouth: '', accessory: '', prop: '', blush: false, flip: false, tile: 'none' }
const drawing = (traits) => ghost.compose({ ...still, ...traits }).replace(/^<rect[^>]*>/, '')
const body = drawing({})
part('body', body)
part('blush', drawing({ blush: true }).replace(body, ''))
for (const [kind, all] of Object.entries({ eyes: ghost.EYES, brows: ghost.BROWS, mouth: ghost.MOUTHS, accessory: ghost.ACCESSORIES, prop: ghost.PROPS })) {
  for (const [name, art] of Object.entries(all)) part(`${kind}-${name}`, art)
}
for (let pose = 1; pose <= 11; pose++) {
  const svg = show(`assets/avatarPoses/pose-${pose}.svg`)
  part(`pose-${pose}`, svg.replace(/^[\s\S]*?<svg[^>]*>/, '').replace(/<\/svg>\s*$/, '').replace(/<rect\b[^>]*\/>/, ''), 300)
}

// The random numbers come from the generator that Kiro Crew ships, not from a copy.
const vendor = readdirSync(bundle).filter((name) => name.endsWith('.js')).map((name) => readFileSync(join(bundle, name), 'utf8'))
const code = vendor.map((text) => text.match(/var (\w+)=-0x80000000,(\w+)=1024;function[\s\S]*?(?=function \w+\(e\)\{let t=e\.attributes\.viewBox)/)).find(Boolean)
if (!code) throw new Error('the random generator was not found in the installed Kiro Crew')
const maker = code[0].match(/function (\w+)\(e=``\)/)[1]
const random = new Function(`${code[0]};return ${maker}`)()

const names = ['theo', 'lena', 'nora', 'ben', 'bot', 'kiro', 'Tom', 'website-helper', 'Jörg', '日本', '🙂', 'a', ...Array.from({ length: 200 }, (_, i) => `bot-${i}`)]
const options = Object.fromEntries(Object.entries(ghost.kiroGhost.schema.properties).map(([key, value]) => [key, value.default]))
const faces = Object.fromEntries(names.map((name) => [name, ghost.kiroGhost.create({ prng: random(name), options }).extra()]))
writeFileSync(join(root, 'CrewKitTests/faces.json'), JSON.stringify(faces) + '\n')
rmSync(work, { recursive: true })
console.log(`${readdirSync(folder).length - 1} parts, ${names.length} faces, for example ${JSON.stringify(faces.theo)}`)
