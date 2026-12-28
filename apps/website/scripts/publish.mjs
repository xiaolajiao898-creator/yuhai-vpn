// 把构建好的官网放进 deploy/site-patch，这个目录可以整个上传到服务器。只动本地文件，不连服务器。
// 用法：npm run publish:local（会先构建、先检查）
import { cp, readdir, rm, stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const website = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dist = path.join(website, 'dist');
const target = path.resolve(website, '../../deploy/site-patch');
// 这几个不是构建出来的，留着。
const keep = new Set(['download/Caddyfile']);

const files = async (dir) => {
  const list = [];
  for (const name of await readdir(dir, { recursive: true })) {
    if ((await stat(path.join(dir, name))).isFile()) list.push(name.split(path.sep).join('/'));
  }
  return list;
};
const built = new Set(await files(dist));
let gone = 0;
for (const name of await files(target)) {
  if (built.has(name) || keep.has(name)) continue;
  await rm(path.join(target, name));
  gone++;
}
await cp(dist, target, { recursive: true });
let bytes = 0;
for (const name of built) bytes += (await stat(path.join(dist, name))).size;
console.log(`deploy/site-patch：${built.size} 个文件，${(bytes / 1048576).toFixed(1)} MB，删掉旧文件 ${gone} 个`);
