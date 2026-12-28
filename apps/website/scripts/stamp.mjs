// 给网页里的每个文件地址加上内容指纹（/assets/site.css?v=1a2b3c4d5e）。
// 文件一变，地址就变，访客马上拿到新的；没变就一直用浏览器里存好的。构建后自动运行。
import { createHash } from 'node:crypto';
import { readdir, readFile, stat, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const dist = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../dist');
const REF = /(?<![\w/.-])(\/(?:assets|register)\/[\w./-]+\.(?:css|js|glsl|bin|webp|png|jpg|svg|woff2))(?![\w?.-])/g;
const sum = (...parts) => { const h = createHash('sha256'); for (const p of parts) h.update(p); return h.digest('hex').slice(0, 10); };

const names = [];
for (const name of await readdir(dist, { recursive: true })) {
  if ((await stat(path.join(dist, name))).isFile()) names.push(name.split(path.sep).join('/'));
}
names.sort();
const seen = new Map(), missing = new Set(), read = (name) => readFile(path.join(dist, name));
const stamp = (text) => text.replace(REF, (all, url) => {
  if (seen.has(url)) return `${url}?v=${seen.get(url)}`;
  missing.add(url);
  return all;
});

// 图片、字体、动作先算；它们不引用别的文件。
const text = names.filter((n) => /\.(css|js|html)$/.test(n));
for (const name of names) if (!text.includes(name)) seen.set(`/${name}`, sum(await read(name)));
// 动作文件的地址是脚本拼出来的，用所有动作合在一起的指纹。
const clips = sum(...await Promise.all(names.filter((n) => n.endsWith('.bin')).map(read)));
// 样式和脚本：先换掉里面的地址，再算自己的指纹。
for (const name of text.filter((n) => !n.endsWith('.html'))) {
  const body = stamp((await read(name)).toString('utf8')).replaceAll('__CLIPS__', clips);
  await writeFile(path.join(dist, name), body);
  seen.set(`/${name}`, sum(body));
}
for (const name of text.filter((n) => n.endsWith('.html'))) {
  await writeFile(path.join(dist, name), stamp((await read(name)).toString('utf8')));
}
if (missing.size) {
  console.error(`这些文件网页里用到了，但没有构建出来：${[...missing].join('、')}`);
  process.exit(1);
}
console.log(`文件指纹：${seen.size} 个`);
