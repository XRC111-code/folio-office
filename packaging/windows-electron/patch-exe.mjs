// 用纯 JS 改写 Windows PE 的图标与版本资源，不依赖 Windows / wine / rcedit。
// 用法：node patch-exe.mjs <源 exe> <输出 exe> <icon.ico>
// 只会重写资源节（.rsrc），代码节与其他资源保持不变。
import fs from 'node:fs';
import * as ResEdit from 'resedit';

const [src, dst, icoPath] = process.argv.slice(2);
if (!src || !dst || !icoPath) {
  console.error('usage: node patch-exe.mjs <in.exe> <out.exe> <icon.ico>');
  process.exit(1);
}

const exe = ResEdit.NtExecutable.from(fs.readFileSync(src), { ignoreCert: true });
const res = ResEdit.NtExecutableResource.from(exe);

const ico = ResEdit.Data.IconFile.from(fs.readFileSync(icoPath));
const icons = ico.icons.map((i) => i.data);
for (const group of ResEdit.Resource.IconGroupEntry.fromEntries(res.entries)) {
  ResEdit.Resource.IconGroupEntry.replaceIconsForResource(
    res.entries,
    group.id,
    group.lang,
    icons,
  );
}

for (const version of ResEdit.Resource.VersionInfo.fromEntries(res.entries)) {
  const lang = version.getAllLanguagesForStringValues()[0] || { lang: 1033, codepage: 1200 };
  version.setStringValues(lang, {
    ProductName: 'Folio Office',
    FileDescription: 'Folio Office',
    CompanyName: 'Folio',
    LegalCopyright: 'Copyright (c) 2026 Folio Office contributors',
    OriginalFilename: 'Folio Office.exe',
  });
  version.setFileVersion(1, 0, 0, 0);
  version.setProductVersion(1, 0, 0, 0);
  version.outputToResourceEntries(res.entries);
}

res.outputResource(exe);
fs.writeFileSync(dst, Buffer.from(exe.generate()));
console.log(`patched ${dst}`);
