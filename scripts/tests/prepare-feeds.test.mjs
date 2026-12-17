import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { prepareFeeds } from '../prepare-feeds.mjs';

const signature = Buffer.alloc(64).toString('base64');
const macFeedXml = tag =>
  `<rss><channel><item><enclosure url="https://github.com/amosnothing/uniswitcher-mac/releases/download/${tag}/Codex-Account-Switcher-macos-arm64.dmg" length="123" sparkle:edSignature="${signature}" /></item></channel></rss>`;

const unifiedRelease = (tag, assets) => ({
  tag_name: tag,
  draft: false,
  prerelease: false,
  assets,
});

test('prepareFeeds fetches multi-page GitHub releases once for the macOS feed', async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'switcher-prepare-feeds-'));
  try {
    const macOutput = path.join(dir, 'site', 'updates', 'macos', 'appcast.xml');
    const requestedUrls = [];

    const page1 = Array.from({ length: 100 }, (_, i) =>
      unifiedRelease(`v0.1.${i}`, []),
    );
    const page2 = [
      unifiedRelease('macos-v0.2.5', [
        { name: 'appcast.xml' },
        { name: 'Codex-Account-Switcher-macos-arm64.dmg' },
      ]),
      unifiedRelease('v0.3.0', [
        { name: 'appcast.xml' },
        { name: 'Codex-Account-Switcher-macos-arm64.dmg' },
      ]),
    ];

    const result = await prepareFeeds({
      fetcher: async url => {
        requestedUrls.push(url);
        if (url.endsWith('per_page=100&page=1')) return { ok: true, json: async () => page1 };
        if (url.endsWith('per_page=100&page=2')) return { ok: true, json: async () => page2 };
        if (url.endsWith('/v0.3.0/appcast.xml')) return { ok: true, text: async () => macFeedXml('v0.3.0') };
        throw new Error(`Unexpected request: ${url}`);
      },
      macOutput,
    });

    assert.deepEqual(result, { mac: 'v0.3.0' });
    assert.deepEqual(requestedUrls, [
      'https://api.github.com/repos/amosnothing/uniswitcher-mac/releases?per_page=100&page=1',
      'https://api.github.com/repos/amosnothing/uniswitcher-mac/releases?per_page=100&page=2',
      'https://github.com/amosnothing/uniswitcher-mac/releases/download/v0.3.0/appcast.xml',
    ]);
    assert.equal(await fs.readFile(macOutput, 'utf8'), macFeedXml('v0.3.0'));
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
});

test('prepareFeeds writes historical macOS appcasts', async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'switcher-prepare-feeds-legacy-'));
  try {
    const macOutput = path.join(dir, 'site', 'updates', 'macos', 'appcast.xml');
    const requestedUrls = [];

    const result = await prepareFeeds({
      fetcher: async url => {
        requestedUrls.push(url);
        if (url.endsWith('per_page=100&page=1')) {
          return {
            ok: true,
            json: async () => [
              unifiedRelease('macos-v0.2.0', [
                { name: 'appcast.xml' },
                { name: 'Codex-Account-Switcher-macos-arm64.dmg' },
              ]),
            ],
          };
        }
        if (url.endsWith('/macos-v0.2.0/appcast.xml')) {
          return { ok: true, text: async () => macFeedXml('macos-v0.2.0') };
        }
        throw new Error(`Unexpected request: ${url}`);
      },
      macOutput,
    });

    assert.deepEqual(result, { mac: 'macos-v0.2.0' });
    assert.equal(requestedUrls.length, 2);
    assert.equal(await fs.readFile(macOutput, 'utf8'), macFeedXml('macos-v0.2.0'));
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
});

test('Pages supports ZIP-only releases but rejects an incomplete Mac update', async () => {
  const assets = [{ name: 'Codex-Account-Switcher-macos-arm64.zip' }];
  const fetcher = async () => Response.json([unifiedRelease('v1.0.1', assets)]);
  assert.deepEqual(await prepareFeeds({ fetcher }), { mac: null });
  assets.push({ name: 'Codex-Account-Switcher-macos-arm64.dmg' });
  await assert.rejects(prepareFeeds({ fetcher }), /signed feed/);
});
