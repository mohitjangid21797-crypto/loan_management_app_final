const MAGIC = 'LMBK';
const VERSION = 1;
const PBKDF2_ITERATIONS = 200_000;

export class CorruptBackupError extends Error {
  constructor(message = 'Not a supported backup file') {
    super(message);
    this.name = 'CorruptBackupError';
  }
}

export class WrongBackupPasswordError extends Error {
  constructor(message = 'Wrong password or damaged backup file.') {
    super(message);
    this.name = 'WrongBackupPasswordError';
  }
}

async function deriveAesKey(password: string, salt: Uint8Array): Promise<CryptoKey> {
  const encoder = new TextEncoder();
  const baseKey = await crypto.subtle.importKey(
    'raw',
    encoder.encode(password),
    'PBKDF2',
    false,
    ['deriveKey'],
  );
  return crypto.subtle.deriveKey(
    {
      name: 'PBKDF2',
      salt: salt.buffer.slice(salt.byteOffset, salt.byteOffset + salt.byteLength) as ArrayBuffer,
      iterations: PBKDF2_ITERATIONS,
      hash: 'SHA-256',
    },
    baseKey,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

/**
 * Encrypts plaintext bytes into the exact binary `.lmbk` v1 format:
 * `"LMBK"` (4 bytes) + version `1` (1 byte) + salt (16 bytes) + IV (12 bytes) + ciphertext + GCM tag (16 bytes).
 */
export async function encryptBackupBytes(data: Uint8Array, password: string): Promise<Uint8Array> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await deriveAesKey(password, salt);

  const encryptedBuf = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv },
    key,
    data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength) as ArrayBuffer,
  );
  const cipherAndTag = new Uint8Array(encryptedBuf);

  const result = new Uint8Array(4 + 1 + 16 + 12 + cipherAndTag.length);
  for (let i = 0; i < 4; i++) {
    result[i] = MAGIC.charCodeAt(i);
  }
  result[4] = VERSION;
  result.set(salt, 5);
  result.set(iv, 21);
  result.set(cipherAndTag, 33);
  return result;
}

export async function decryptBackupBytes(fileBytes: Uint8Array, password: string): Promise<Uint8Array> {
  if (fileBytes.length < 49) {
    throw new CorruptBackupError();
  }
  const magic = String.fromCharCode(fileBytes[0], fileBytes[1], fileBytes[2], fileBytes[3]);
  if (magic !== MAGIC || fileBytes[4] !== VERSION) {
    throw new CorruptBackupError();
  }
  const salt = fileBytes.slice(5, 21);
  const iv = fileBytes.slice(21, 33);
  const cipherAndTag = fileBytes.slice(33);

  const key = await deriveAesKey(password, salt);
  try {
    const plainBuf = await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv },
      key,
      cipherAndTag,
    );
    return new Uint8Array(plainBuf);
  } catch {
    throw new WrongBackupPasswordError();
  }
}

export function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

export function base64ToBytes(base64: string): Uint8Array {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}
