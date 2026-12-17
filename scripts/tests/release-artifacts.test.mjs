import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import test from 'node:test';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { verifyReleaseArtifacts } from '../verify-release-artifacts.mjs';

test('publishing requires an intact DMG and matching signed appcast', async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'switcher-assets-'));
  const mac = 'Codex-Account-Switcher-macos-arm64.dmg';
  const macKeys = crypto.generateKeyPairSync('ed25519');
  const macPublicKey = Buffer.from(macKeys.publicKey.export({ format: 'jwk' }).x, 'base64url').toString('base64');
  try {
    await fs.writeFile(path.join(dir, mac), mac);
    const digest = crypto.createHash('sha256').update(mac).digest('hex');
    await fs.writeFile(path.join(dir, mac + '.sha256'), digest + '  ' + mac + '\n');
    const macSignature = crypto.sign(null, Buffer.from(mac), macKeys.privateKey).toString('base64');
    const macSize = Buffer.byteLength(mac);
    const xml = `<rss><sparkle:version>1.2.3</sparkle:version><sparkle:shortVersionString>1.2.3</sparkle:shortVersionString><enclosure url="https://github.com/amosnothing/uniswitcher-mac/releases/download/v1.2.3/${mac}" length="${macSize}" sparkle:edSignature="${macSignature}" /></rss>`;
    await fs.writeFile(path.join(dir, 'appcast.xml'), xml);

    await verifyReleaseArtifacts(dir, 'v1.2.3', macPublicKey);
    await assert.rejects(verifyReleaseArtifacts(dir, 'v1.2.4', macPublicKey));
    await fs.writeFile(path.join(dir, 'appcast.xml'), xml.replace('>1.2.3<', '>1.2.2<'));
    await assert.rejects(verifyReleaseArtifacts(dir, 'v1.2.3', macPublicKey), /version differs/);
    await fs.writeFile(path.join(dir, 'appcast.xml'), xml.replace(`length="${macSize}"`, `length="${macSize + 1}"`));
    await assert.rejects(verifyReleaseArtifacts(dir, 'v1.2.3', macPublicKey), /size does not match/);
    const otherMacSignature = crypto.sign(null, Buffer.from('wrong DMG'), macKeys.privateKey).toString('base64');
    await fs.writeFile(path.join(dir, 'appcast.xml'), xml.replace(macSignature, otherMacSignature));
    await assert.rejects(verifyReleaseArtifacts(dir, 'v1.2.3', macPublicKey), /signature is invalid/);
    await fs.writeFile(path.join(dir, 'appcast.xml'), xml);
    await fs.writeFile(path.join(dir, mac), 'corrupt');
    await assert.rejects(verifyReleaseArtifacts(dir, 'v1.2.3', macPublicKey), /Checksum mismatch/);
    await fs.unlink(path.join(dir, mac));
    await assert.rejects(verifyReleaseArtifacts(dir, 'v1.2.3', macPublicKey), /ENOENT/);
  } finally { await fs.rm(dir, { recursive: true }); }
});
