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
const section = marked(html);
const listing = section.match(/^<div class="highlight"><pre>(?:<span><\/span>)?<code>([\s\S]*?)<\/code><\/pre><\/div>/);
const end = '<!-- /nimplay:retry-delay -->';
if (!source || !listing || section.split(end).length !== 2) throw Error('Missing retry delay example.');

// Keep line numbers out of the source used by Copy, Edit and the producer.
const version = '2.4.4';
const rows = listing[1].replace(/^(.*)\n/gm, (_, line) =>
  `<span class="retry-line${line.includes('>1500<') ? ' focus-line' : ''}">${line}</span>\n`,
);
const block = `<div class="highlight no-copy retry">
<div class="retry-file"><span aria-hidden="true">&gt;_</span> main.nim <small>Nim ${version}</small></div>
<nim-play version="${version}" editable>
<pre data-nim-example="retry-delay"><code>${rows}</code></pre>
<template data-expected>Retry-After: 2&#10;</template>
</nim-play></div>
<p class="nimplay-hint"><strong>Try it</strong> Choose <b>Edit</b>, change <code>1500</code> to <code>2000</code>,
then select <b>Compile and check</b>.</p>
<div class="retry-fallback">`;
const page = html.replace(listing[0], () => block).replace(end, '</div>');
const work = mkdtempSync(resolve(site, '../nimplay-'));
try {
  writeFileSync(join(work, 'index.html'), page);
  writeFileSync(join(work, 'main.nim'), source[1]);
  const manifest = join(work, 'manifest.json');
  writeFileSync(
    manifest,
    JSON.stringify([{ id: 'retry-delay', source: 'main.nim', html: 'index.html', nimVersion: version }]),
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
  cpSync(join(import.meta.dirname, 'nimplay.css'), join(staged, 'nimplay.css'));
  symlinkSync(join(nimplay, 'build/sdk-site'), join(staged, 'mirror'), 'dir');
  renameSync(programs, join(staged, 'programs'));
  writeFileSync(
    join(staged, article),
    page.replace('</head>', () => '<link rel="stylesheet" href="../../nimplay.css">\n' + tag + '\n</head>'),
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
