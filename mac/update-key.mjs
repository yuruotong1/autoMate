// Sparkle 2.11's key-file format is a base64-encoded 32-byte Ed25519 seed.
// Use Node's standard crypto implementation; never print a private key.
import {createPrivateKey, createPublicKey, generateKeyPairSync} from 'node:crypto'
import {readFileSync, writeFileSync} from 'node:fs'

const [command, path] = process.argv.slice(2)
if (command === 'generate' && path) {
  const {privateKey, publicKey} = generateKeyPairSync('ed25519')
  const seed = Buffer.from(privateKey.export({format:'jwk'}).d, 'base64url')
  writeFileSync(path, seed.toString('base64') + '\n', {mode:0o600, flag:'wx'})
  console.log(Buffer.from(publicKey.export({format:'jwk'}).x, 'base64url').toString('base64'))
} else if (command === 'public' && path) {
  const encoded = readFileSync(path, 'utf8').trim()
  const seed = Buffer.from(encoded, 'base64')
  if (seed.length !== 32 || seed.toString('base64') !== encoded) {
    throw Error('Expected a Sparkle key file containing a base64-encoded 32-byte seed')
  }
  const privateKey = createPrivateKey({format:'der', type:'pkcs8',
    key:Buffer.concat([Buffer.from('302e020100300506032b657004220420','hex'), seed])})
  console.log(Buffer.from(createPublicKey(privateKey).export({format:'jwk'}).x, 'base64url').toString('base64'))
} else {
  throw Error('Usage: node mac/update-key.mjs generate|public PRIVATE_KEY_FILE')
}
