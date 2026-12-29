// Build a local copy of the handbook. Keep the Pages artifact free of preview assets.
import { execFileSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';

if (process.argv.length !== 3) throw Error('Usage: node site/nimplay.mjs PATH_TO_NIMPLAY');
const nimplay = realpathSync(process.argv[2]);
const site = resolve(import.meta.dirname, '../nimcache/site');
const preview = resolve(site, '../preview/sersir');
const article = 'guide/conversions/index.html';
const read = (path) => readFileSync(path, 'utf8');
const marked = (text) => {
  const parts = text.split('<!-- nimplay:retry-delay -->');
  if (parts.length !== 2) throw Error('Expected one marked retry delay example. Rebuild the handbook.');
  return parts[1].trimStart();
};
const source = marked(read(join(site, 'guide/conversions.md'))).match(/^```nim\n([\s\S]+?\n)```/);
const html = read(join(site, article));
const listing = marked(html).match(/^<div class="highlight"><pre>([\s\S]*?)<\/pre><\/div>/);
if (!source || !listing) throw Error('Missing retry delay source or highlighted code.');

// The theme otherwise puts its own copy button inside the source. Keep all other fences intact.
const block = `<div class="highlight no-copy"><nim-play version="2.4.4" editable>
<pre data-nim-example="retry-delay">${listing[1]}</pre>
<template data-expected>Retry-After: 2&#10;</template>
</nim-play></div>
<p class="nimplay-hint">Use <strong>Edit</strong> to try <code>2000</code> ms,
then choose <strong>Compile and check</strong>.</p>`;
const page = html.replace(listing[0], () => block);
const work = mkdtempSync(resolve(site, '../nimplay-'));
try {
  writeFileSync(join(work, 'index.html'), page);
  writeFileSync(join(work, 'retry.nim'), source[1]);
  const manifest = join(work, 'manifest.json');
  writeFileSync(
    manifest,
    JSON.stringify([{ id: 'retry-delay', source: 'retry.nim', html: 'index.html', nimVersion: '2.4.4' }]),
  );
  const programs = join(work, 'programs');
  execFileSync(process.execPath, ['tools/precompile.mjs', manifest, programs], {
    cwd: nimplay,
    stdio: 'inherit',
  });
  const tag = read(join(programs, 'snippet.txt'))
    .replace('<script ', '<script data-auto="false" ')
    .replace('data-examples="/programs/"', 'data-examples="/sersir/programs/"')
    .replace(/\sdata-artifacts="[^"]+"/, '')
    .replace(/src="[^"]+\/sdk\//, 'src="/sersir/mirror/sdk/');
  if (!tag.includes('src="/sersir/mirror/sdk/') || !tag.includes('integrity="sha384-'))
    throw Error('Expected a pinned Embed tag.');

  const staged = join(work, 'sersir');
  cpSync(site, staged, { recursive: true });
  symlinkSync(join(nimplay, 'build/sdk-site'), join(staged, 'mirror'), 'dir');
  renameSync(programs, join(staged, 'programs'));
  writeFileSync(
    join(staged, article),
    page.replace('</head>', () => tag + '\n</head>'),
  );

  const previous = join(work, 'previous');
  mkdirSync(dirname(preview), { recursive: true });
  if (existsSync(preview)) {
    if (
      realpathSync(preview) !== preview ||
      !lstatSync(join(preview, 'mirror')).isSymbolicLink() ||
      !read(join(preview, article)).includes('data-nim-example="retry-delay"')
    )
      throw Error('Expected the generated Sersir preview at ' + preview);
    renameSync(preview, previous);
  }
  try {
    renameSync(staged, preview);
  } catch (error) {
    if (existsSync(previous)) renameSync(previous, preview);
    throw error;
  }
} finally {
  rmSync(work, { recursive: true, force: true });
}
