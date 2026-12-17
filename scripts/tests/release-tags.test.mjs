import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { validateReleaseTag } from '../validate-release-tag.mjs';

test('one tag must match both build version sources', () => {
  const version = fs.readFileSync('Sources/SwitcherCore/Models.swift', 'utf8')
    .match(/public static let current = "([^"]+)"/)[1];
  assert.equal(validateReleaseTag(`v${version}`), version);
  for (const tag of [`macos-v${version}`, 'v01.1.0', 'v0.1', 'v0.1.0-rc1', 'v999.0.0']) {
    assert.throws(() => validateReleaseTag(tag));
  }
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'switcher-version-'));
  try {
    for (const file of ['Sources/SwitcherCore/Models.swift', 'scripts/package-local-app.sh']) {
      fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
      fs.copyFileSync(file, path.join(root, file));
    }
    const script = path.join(root, 'scripts/package-local-app.sh');
    fs.writeFileSync(script, fs.readFileSync(script, 'utf8').replace(version, '999.0.0'));
    assert.throws(() => validateReleaseTag(`v${version}`, root), /unified version sources/);
  } finally { fs.rmSync(root, { recursive: true }); }
});

test('publication waits for the validated Mac build', () => {
  const release = fs.readFileSync('.github/workflows/release.yml', 'utf8');
  assert.match(release, /tags:\s*\n\s*- "v\*"/);
  assert.match(release, /needs: \[validate, macos\]/);
  assert.match(release, /verify-release-artifacts\.mjs/);
  assert.match(release, /--draft --verify-tag/);
  assert.match(release, /--draft=false --latest/);
});

test('signed publication is explicitly opt-in for manual ZIP releases', () => {
  const release = fs.readFileSync('.github/workflows/release.yml', 'utf8');
  assert.match(release, /validate:\s*\n(?:\s*#[^\n]*\n)*\s*if: vars\.ENABLE_SIGNED_RELEASES == 'true'/);
  assert.match(release, /macos:\s*\n\s*needs: validate/);
});
