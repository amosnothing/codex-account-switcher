import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import { repository } from '../prepare-feeds.mjs';
import { validateMacFeed } from '../prepare-macos-feed.mjs';

const expectedRepository = 'amosnothing/uniswitcher-mac';
const pagesBase = 'https://amosnothing.github.io/uniswitcher-mac';
const read = file => fs.readFileSync(file, 'utf8');

test('app and release tooling use the fork update channel consistently', () => {
  assert.equal(repository, expectedRepository);
  const packageScript = read('scripts/package-local-app.sh');
  assert.ok(packageScript.includes(`SUFeedURL -string "${pagesBase}/updates/macos/appcast.xml"`));
});

test('macOS rejects upstream assets in the fork channel', () => {
  const xml = `<rss><enclosure url="https://github.com/${expectedRepository}/releases/download/v1.0.0/Codex-Account-Switcher-macos-arm64.dmg" length="123" sparkle:edSignature="${Buffer.alloc(64).toString('base64')}" /></rss>`;
  validateMacFeed(xml, 'v1.0.0');
  assert.throws(() => validateMacFeed(
    xml.replace(expectedRepository, 'liuzhao1225/codex-account-switcher'), 'v1.0.0'));
});

test('UniSwitch keeps its macOS update identity and ships the current menu bar artwork', () => {
  const script = read('scripts/package-local-app.sh');
  assert.ok(script.includes('APP_DIR="$BUILD_DIR/UniSwitch.app"'));
  const release = read('.github/workflows/release.yml');
  assert.ok(release.includes('test "$app_name" = "UniSwitch.app"'));
  assert.ok(release.includes('ditto "$app_path" "$dmg_root/$app_name"'));
  assert.ok(release.includes('mounted_app="$mount_point/$app_name"'));
  for (const key of ['CFBundleDisplayName', 'CFBundleName']) {
    assert.ok(script.includes(`${key} -string "UniSwitch"`));
  }
  assert.ok(script.includes('CFBundleIdentifier -string com.liuzhao.codex-account-switcher'));
  assert.deepEqual(
    fs.readFileSync('Sources/CodexAccountSwitcher/Resources/account-switcher-logo.png'),
    fs.readFileSync('assets/account-switcher-logo.png'));
});
