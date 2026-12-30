// Apple App Attest verification.
// https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server
import { createHash, createPublicKey, createVerify, X509Certificate, type KeyObject } from "node:crypto";
import { decode } from "cbor-x";

export interface AppIdentity {
  /** "TEAMID.bundle.identifier" */
  appId: string;
  rootCertificate: X509Certificate;
  allowDevelopment: boolean;
}

const sha256 = (...parts: Uint8Array[]) => {
  const hash = createHash("sha256");
  for (const part of parts) hash.update(part);
  return hash.digest();
};

const NONCE_OID = Buffer.from("06092a864886f763640802", "hex");
// extnValue OCTET STRING -> SEQUENCE -> [1] -> OCTET STRING (32 bytes)
const NONCE_WRAPPER = Buffer.from("04263024a1220420", "hex");

const AAGUID_PRODUCTION = Buffer.concat([Buffer.from("appattest"), Buffer.alloc(7)]);
const AAGUID_DEVELOPMENT = Buffer.from("appattestdevelop");

function assert(condition: unknown, what: string): asserts condition {
  if (!condition) throw new Error(`attestation: ${what}`);
}

function uncompressedPoint(key: KeyObject): Buffer {
  const jwk = key.export({ format: "jwk" });
  assert(jwk.kty === "EC" && jwk.crv === "P-256" && jwk.x && jwk.y, "key is not P-256");
  return Buffer.concat([Buffer.from([4]), Buffer.from(jwk.x, "base64url"), Buffer.from(jwk.y, "base64url")]);
}

/** Verifies a new device key and returns its public key as PEM. */
export function verifyAttestation(
  identity: AppIdentity,
  keyId: Buffer,
  attestation: Buffer,
  challenge: string,
  now = new Date(),
): string {
  const object = decode(attestation);
  assert(object?.fmt === "apple-appattest", "unexpected format");
  const x5c: unknown = object.attStmt?.x5c;
  assert(Array.isArray(x5c) && x5c.length === 2, "unexpected certificate chain");
  const authData = Buffer.from(object.authData);

  const [leaf, intermediate] = x5c.map((der) => new X509Certificate(Buffer.from(der as Uint8Array))) as [
    X509Certificate,
    X509Certificate,
  ];
  const chain = [leaf, intermediate, identity.rootCertificate];
  for (const cert of chain) {
    assert(new Date(cert.validFrom) <= now && now <= new Date(cert.validTo), "certificate not valid now");
  }
  assert(intermediate.ca, "intermediate is not a CA");
  assert(leaf.verify(intermediate.publicKey), "leaf signature");
  assert(intermediate.verify(identity.rootCertificate.publicKey), "intermediate signature");

  const nonce = sha256(authData, sha256(Buffer.from(challenge)));
  assert(leaf.raw.includes(Buffer.concat([NONCE_OID, NONCE_WRAPPER, nonce])), "nonce mismatch");

  assert(sha256(uncompressedPoint(leaf.publicKey)).equals(keyId), "key id mismatch");

  assert(authData.length >= 55, "authenticator data too short");
  assert(authData.subarray(0, 32).equals(sha256(Buffer.from(identity.appId))), "app id mismatch");
  assert(authData.readUInt32BE(33) === 0, "counter is not zero");
  const aaguid = authData.subarray(37, 53);
  assert(
    aaguid.equals(AAGUID_PRODUCTION) || (identity.allowDevelopment && aaguid.equals(AAGUID_DEVELOPMENT)),
    "environment mismatch",
  );
  const length = authData.readUInt16BE(53);
  assert(authData.subarray(55, 55 + length).equals(keyId), "credential id mismatch");

  return leaf.publicKey.export({ type: "spki", format: "pem" }).toString();
}

/** Verifies one signed request and returns the device's new counter. */
export function verifyAssertion(
  identity: AppIdentity,
  publicKeyPem: string,
  previousCounter: number,
  assertion: Buffer,
  clientData: Buffer,
): number {
  const object = decode(assertion);
  const authData = Buffer.from(object?.authenticatorData ?? []);
  assert(authData.length >= 37, "authenticator data too short");
  assert(authData.subarray(0, 32).equals(sha256(Buffer.from(identity.appId))), "app id mismatch");

  const nonce = sha256(authData, sha256(clientData));
  const valid = createVerify("sha256")
    .update(nonce)
    .verify(createPublicKey(publicKeyPem), Buffer.from(object.signature));
  assert(valid, "bad signature");

  const counter = authData.readUInt32BE(33);
  assert(counter > previousCounter, "replayed request");
  return counter;
}
