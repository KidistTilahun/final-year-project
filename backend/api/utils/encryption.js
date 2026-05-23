const crypto = require('crypto');

/**
 * Field-level encryption utility for sensitive student data
 * Compliant with Ethiopia's Personal Data Protection Proclamation No. 1320/2023
 * Uses AES-256-GCM for authenticated encryption
 */

// Encryption key should be stored in environment variables
const ENCRYPTION_KEY = process.env.ENCRYPTION_KEY || crypto.randomBytes(32).toString('hex');
const ALGORITHM = 'aes-256-gcm';
const IV_LENGTH = 16;
const SALT_LENGTH = 64;
const TAG_LENGTH = 16;
const TAG_POSITION = SALT_LENGTH;
const ENCRYPTED_POSITION = TAG_POSITION + TAG_LENGTH;

/**
 * Derive a key from the master encryption key using PBKDF2
 * This allows key rotation without re-encrypting all data
 */
function deriveKey(masterKey, salt) {
  return crypto.pbkdf2Sync(masterKey, salt, 100000, 32, 'sha256');
}

/**
 * Encrypt sensitive data
 * @param {string} plaintext - Data to encrypt
 * @returns {string} - Base64 encoded encrypted data (salt + tag + ciphertext)
 */
function encrypt(plaintext) {
  if (!plaintext) return null;
  
  try {
    const salt = crypto.randomBytes(SALT_LENGTH);
    const key = deriveKey(ENCRYPTION_KEY, salt);
    const iv = crypto.randomBytes(IV_LENGTH);
    
    const cipher = crypto.createCipheriv(ALGORITHM, key, iv);
    
    let encrypted = cipher.update(String(plaintext), 'utf8', 'hex');
    encrypted += cipher.final('hex');
    
    const tag = cipher.getAuthTag();
    
    // Combine: salt + tag + iv + encrypted
    const combined = Buffer.concat([
      salt,
      tag,
      iv,
      Buffer.from(encrypted, 'hex')
    ]);
    
    return combined.toString('base64');
  } catch (error) {
    console.error('Encryption error:', error);
    throw new Error('Failed to encrypt sensitive data');
  }
}

/**
 * Decrypt sensitive data
 * @param {string} ciphertext - Base64 encoded encrypted data
 * @returns {string} - Decrypted plaintext
 */
function decrypt(ciphertext) {
  if (!ciphertext) return null;
  
  try {
    const combined = Buffer.from(ciphertext, 'base64');
    
    const salt = combined.slice(0, SALT_LENGTH);
    const tag = combined.slice(TAG_POSITION, ENCRYPTED_POSITION);
    const iv = combined.slice(ENCRYPTED_POSITION, ENCRYPTED_POSITION + IV_LENGTH);
    const encrypted = combined.slice(ENCRYPTED_POSITION + IV_LENGTH);
    
    const key = deriveKey(ENCRYPTION_KEY, salt);
    
    const decipher = crypto.createDecipheriv(ALGORITHM, key, iv);
    decipher.setAuthTag(tag);
    
    let decrypted = decipher.update(encrypted, undefined, 'utf8');
    decrypted += decipher.final('utf8');
    
    return decrypted;
  } catch (error) {
    console.error('Decryption error:', error);
    throw new Error('Failed to decrypt sensitive data');
  }
}

/**
 * Hash sensitive identifiers for comparison without storing plaintext
 * Uses SHA-256 for one-way hashing
 * @param {string} data - Data to hash
 * @returns {string} - Hex encoded hash
 */
function hashIdentifier(data) {
  if (!data) return null;
  
  return crypto
    .createHash('sha256')
    .update(String(data).trim().toLowerCase())
    .digest('hex');
}

/**
 * Mask sensitive data for display purposes
 * Shows only last 4 characters for IDs, partial for other data
 * @param {string} data - Sensitive data to mask
 * @param {string} type - Type of data (id, phone, email, etc.)
 * @returns {string} - Masked data
 */
function maskSensitiveData(data, type = 'default') {
  if (!data) return null;
  
  const str = String(data);
  
  switch (type) {
    case 'id':
      // Show last 4 characters
      return str.length > 4 ? '*'.repeat(str.length - 4) + str.slice(-4) : str;
    case 'phone':
      // Show last 4 digits
      return str.length > 4 ? str.slice(0, -4).replace(/\d/g, '*') + str.slice(-4) : str;
    case 'email':
      // Show first 2 chars and domain
      const [local, domain] = str.split('@');
      if (domain) {
        return local.slice(0, 2) + '*'.repeat(Math.max(local.length - 2, 0)) + '@' + domain;
      }
      return str;
    case 'tin':
      // Show last 4 characters
      return str.length > 4 ? '*'.repeat(str.length - 4) + str.slice(-4) : str;
    default:
      // Show first and last character
      return str.length > 2 ? str[0] + '*'.repeat(str.length - 2) + str.slice(-1) : str;
  }
}

/**
 * Validate encryption key is properly configured
 * @returns {boolean}
 */
function isEncryptionConfigured() {
  return ENCRYPTION_KEY && ENCRYPTION_KEY.length >= 32;
}

module.exports = {
  encrypt,
  decrypt,
  hashIdentifier,
  maskSensitiveData,
  isEncryptionConfigured,
  ALGORITHM,
};
