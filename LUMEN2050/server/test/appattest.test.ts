import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash, createPrivateKey, createPublicKey, createSign, X509Certificate } from "node:crypto";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { encode } from "cbor-x";
import { verifyAssertion, verifyAttestation, type AppIdentity } from "../src/appattest.js";

// A throwaway CA hierarchy that stands in for Apple's, so every check can be exercised.
const sha256 = (...p: Uint8Array[]) => createHash("sha256").update(Buffer.concat(p)).digest();
const dir = mkdtempSync(join(tmpdir(), "attest-"));
const path = (name: string) => join(dir, name);
const openssl = (...args: string[]) => execFileSync("openssl", args, { stdio: "pipe" });
const newKey = (name: string) => openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", path(name));

function issue(name: string, ca: string, extensions: string) {
  writeFileSync(path(`${name}.ext`), extensions);
  openssl("req", "-new", "-key", path(`${name}.key`), "-subj", `/CN=${name}`, "-out", path(`${name}.csr`));
  openssl("x509", "-req", "-in", path(`${name}.csr`), "-CA", path(`${ca}.pem`), "-CAkey", path(`${ca}.key`),
    "-CAcreateserial", "-days", "2", "-extfile", path(`${name}.ext`), "-out", path(`${name}.pem`));
  return new X509Certificate(readFileSync(path(`${name}.pem`)));
}

for (const name of ["root.key", "intermediate.key", "leaf.key"]) newKey(name);
openssl("req", "-x509", "-new", "-key", path("root.key"), "-subj", "/CN=root", "-days", "2", "-out", path("root.pem"));
const root = new X509Certificate(readFileSync(path("root.pem")));
const intermediate = issue("intermediate", "root", "basicConstraints=critical,CA:TRUE\n");

const identity: AppIdentity = { appId: "TEAM123456.com.example.lumen2050", rootCertificate: root, allowDevelopment: false };
const leafKey = createPrivateKey(readFileSync(path("leaf.key")));
const jwk = createPublicKey(leafKey).export({ format: "jwk" });
const keyId = sha256(Buffer.from([4]), Buffer.from(jwk.x!, "base64url"), Buffer.from(jwk.y!, "base64url"));

const uint32 = (n: number) => { const b = Buffer.alloc(4); b.writeUInt32BE(n); return b; };
const rpId = sha256(Buffer.from(identity.appId));

function attestation(challenge: string, aaguid = Buffer.concat([Buffer.from("appattest"), Buffer.alloc(7)])) {
  const authData = Buffer.concat([rpId, Buffer.from([0x40]), uint32(0), aaguid, Buffer.from([0, 32]), keyId]);
  const nonce = sha256(authData, sha256(Buffer.from(challenge)));
  const leaf = issue("leaf", "intermediate", `1.2.840.113635.100.8.2=DER:3024a1220420${nonce.toString("hex")}\n`);
  return Buffer.from(encode({ fmt: "apple-appattest", attStmt: { x5c: [leaf.raw, intermediate.raw] }, authData }));
}

test("accepts a valid attestation and rejects tampering", () => {
  const good = attestation("challenge-1");
  assert.match(verifyAttestation(identity, keyId, good, "challenge-1"), /BEGIN PUBLIC KEY/);
  assert.throws(() => verifyAttestation(identity, keyId, good, "challenge-2"), /nonce/);
  assert.throws(() => verifyAttestation(identity, sha256(Buffer.from("x")), good, "challenge-1"), /key id/);
  assert.throws(() => verifyAttestation({ ...identity, appId: "OTHER.app" }, keyId, good, "challenge-1"), /app id/);
  assert.throws(() => verifyAttestation({ ...identity, rootCertificate: intermediate }, keyId, good, "challenge-1"),
    /signature/);
  const development = attestation("c", Buffer.from("appattestdevelop"));
  assert.throws(() => verifyAttestation(identity, keyId, development, "c"), /environment/);
  assert.ok(verifyAttestation({ ...identity, allowDevelopment: true }, keyId, development, "c"));
});

test("accepts each signed request once", () => {
  const pem = createPublicKey(leafKey).export({ type: "spki", format: "pem" }).toString();
  const clientData = Buffer.from("/v1/analyze/food\n{}");
  const authData = Buffer.concat([rpId, Buffer.from([0]), uint32(5)]);
  const signature = createSign("sha256").update(sha256(authData, sha256(clientData))).sign(leafKey);
  const assertion = Buffer.from(encode({ signature, authenticatorData: authData }));

  assert.equal(verifyAssertion(identity, pem, 4, assertion, clientData), 5);
  assert.throws(() => verifyAssertion(identity, pem, 5, assertion, clientData), /replayed/);
  assert.throws(() => verifyAssertion(identity, pem, 4, assertion, Buffer.from("changed")), /signature/);
});
