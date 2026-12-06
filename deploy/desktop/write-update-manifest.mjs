import { readFileSync, statSync, writeFileSync } from 'node:fs'

const [repository, tag] = process.argv.slice(2)
const version = readFileSync('version.txt', 'utf8').trim()
if (!/^[\w.-]+\/[\w.-]+$/.test(repository) || !/^\d+\.\d+\.\d+$/.test(version) || tag !== `v${version}`) {
  throw new Error('The desktop updater requires a valid repository and a versioned release tag.')
}

const releases = `https://github.com/${repository}/releases`
const endpoint = readFileSync('update-endpoint.txt', 'utf8').trim()
if (endpoint !== `${releases}/latest/download/latest.json`) {
  throw new Error('The public download repository does not match the updater endpoint embedded in the desktop app.')
}

const assets = {
  'darwin-aarch64': 'TRPG-Chat-macos-arm64.app.tar.gz',
  'windows-x86_64': 'TRPG-Chat-windows-x64-setup.exe',
  'linux-x86_64': 'TRPG-Chat-linux-x64.AppImage',
}

const platforms = Object.fromEntries(
  Object.entries(assets).map(([platform, filename]) => {
    const artifact = statSync(filename)
    const signature = readFileSync(`${filename}.sig`, 'utf8').trim()
    const decoded = Buffer.from(signature, 'base64')
    if (!artifact.isFile() || !artifact.size || !signature || decoded.toString('base64') !== signature) {
      throw new Error(`The updater bundle for ${platform} or its signature is missing or invalid.`)
    }
    const comment = decoded
      .toString('utf8')
      .split(/\r?\n/)
      .find((line) => line.startsWith('trusted comment: '))
    if (!comment?.split('\t').includes(`version:${version}`)) {
      throw new Error(`The updater signature for ${platform} does not declare ${version}.`)
    }
    return [platform, { signature, url: `${releases}/download/${tag}/${filename}` }]
  }),
)

writeFileSync('latest.json', JSON.stringify({ version, pub_date: new Date().toISOString(), platforms }, null, 2) + '\n')
