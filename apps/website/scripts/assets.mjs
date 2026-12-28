// 官网首页用的艾丽动作、星球着色器和海岸线图都来自 App，这里在构建前搬过来，不另存一份原稿。
// 生成的文件在 .gitignore 里；改了 App 的素材，重新 npm run build 就会跟着变。
import { copyFile, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const website = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const mobile = path.resolve(website, '../mobile');
const out = path.join(website, 'public');

/** App 的着色器（Flutter 写法）改成浏览器能用的 WebGL 1 写法，算法一个字不动。 */
export function webShader(source) {
  let s = source
    .replace(/^#version.*$/m, '')
    .replace(/^#include.*$/m, '')
    .replace(/^out vec4 fragColor;$/m, '')
    .replace(/\btexture\(/g, 'texture2D(')
    .replace(/void main\(\) \{[\s\S]*\}\s*$/, '');
  if (/\bfragColor\b|FlutterFragCoord|#include/.test(s)) throw new Error('planet.frag 的写法变了，请更新 assets.mjs');
  s = s.replace('precision highp float;', 'precision highp float;\nuniform float uH;');
  return `${s.trim()}\n\nvoid main() {\n  gl_FragColor = planet(vec2(gl_FragCoord.x, uH - gl_FragCoord.y));\n}\n`;
}

async function main() {
  const aili = path.join(out, 'assets/aili');
  await rm(aili, { recursive: true, force: true }); // 先清掉，免得留下已经不用的动作
  await mkdir(aili, { recursive: true });
  await mkdir(path.join(out, 'register'), { recursive: true });
  // 手机上用的小一号的 hi、idle、look 在 public/assets/aili-m，由 App 的 tool/design/pack_sprites.py 生成。
  const clips = ['idle', 'hi', 'look', 'start', 'run', 'arrive', ...Array.from({ length: 4 }, (_, i) => `start_${i + 1}`)];
  for (const name of clips) await copyFile(path.join(mobile, `assets/aili/${name}.bin`), path.join(aili, `${name}.bin`));
  await copyFile(path.join(mobile, 'assets/aili/NOTICE.txt'), path.join(aili, 'NOTICE.txt'));
  await copyFile(path.join(mobile, 'assets/images/earth.webp'), path.join(out, 'assets/earth.webp'));
  await mkdir(path.join(out, 'assets/flags'), { recursive: true });
  for (const code of ['jp', 'de', 'us', 'sg']) await copyFile(path.join(mobile, `assets/flags/${code}.webp`), path.join(out, `assets/flags/${code}.webp`));
  const shader = webShader(await readFile(path.join(mobile, 'shaders/planet.frag'), 'utf8'));
  await writeFile(path.join(out, 'assets/planet.glsl'), shader);
  // 线上的注册页固定从这个地址取脚本（服务端测试也核对它）。
  await copyFile(path.join(out, 'assets/web-register.js'), path.join(out, 'register/register.js'));
  console.log(`素材好了：${clips.length} 段动作、星球图、着色器`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) await main();
