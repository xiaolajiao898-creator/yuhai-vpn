// 官网字体是按用到的字裁过的。改了文案又没重新裁，新字会用系统字体显示，一行里粗细不一样。
// 构建后运行；缺字就报错，并说明怎么补。
import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const website = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dist = path.join(website, 'dist');
const { all, heavy } = JSON.parse(await readFile(path.join(website, 'public/assets/fonts/chars.json'), 'utf8'));
const plain = (html) => html
  .replace(/<!--[\s\S]*?-->/g, '')
  .replace(/<(script|style|svg)\b[\s\S]*?<\/\1>/g, '')
  .replace(/<[^>]+>/g, '')
  .replace(/&[a-z#0-9]+;/gi, '');
const missing = (text, have) => [...new Set(text)].filter((c) => c.trim() && !have.includes(c));

let bad = false;
for (const file of await readdir(dist, { recursive: true })) {
  if (!file.endsWith('.html')) continue;
  const html = await readFile(path.join(dist, file), 'utf8');
  const heads = [...html.matchAll(/<(h[123])\b[^>]*>([\s\S]*?)<\/\1>/g)].map((m) => m[2]).join('');
  const lost = [...missing(plain(html), all), ...missing(plain(heads), heavy)];
  if (lost.length) {
    bad = true;
    console.error(`${file}：字体里缺 ${lost.join('')}`);
  }
}
if (bad) {
  console.error('在仓库根目录运行：python3 deploy/site-font-subset.py，再构建一次');
  process.exit(1);
}
console.log('字体不缺字');
