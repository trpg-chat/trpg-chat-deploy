import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'

const privateBase = 'https://github.com/trpg-chat/trpg-chat-deploy/releases/latest/download'
const previewUrl = 'https://github.com/trpg-chat/trpg-chat-desktop/releases/download/v0.1.0/TRPG-Chat-0.1.0-macos-arm64.zip'

function httpsUrl(value, name) {
  const url = new URL(value)
  if (url.protocol !== 'https:' || url.username || url.password) {
    throw new Error(`${name} must be an HTTPS URL without credentials`)
  }
  return url
}

function escapeAttribute(value) {
  return value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
}

const configuredBase = process.env.DESKTOP_RELEASE_BASE_URL?.trim()
const configuredMac = process.env.DESKTOP_DOWNLOAD_URL?.trim()
let base = ''
if (configuredBase) {
  const url = httpsUrl(configuredBase, 'DESKTOP_RELEASE_BASE_URL')
  if (url.search || url.hash) throw new Error('DESKTOP_RELEASE_BASE_URL cannot contain a query or fragment')
  base = url.href.replace(/\/$/, '')
}

const macUrl = configuredMac
  ? httpsUrl(configuredMac, 'DESKTOP_DOWNLOAD_URL').href
  : base ? `${base}/TRPG-Chat-macos-arm64.zip` : previewUrl
const platforms = [
  ['macos', 'macOS · Apple 芯片', 'macOS 12 或更新版本', '下载 ZIP', macUrl],
  ['windows', 'Windows · x64', 'Windows 安装程序', '下载 EXE', base && `${base}/TRPG-Chat-windows-x64-setup.exe`],
  ['linux', 'Linux · x64', 'AppImage 下载后需授予执行权限', '下载 AppImage', base && `${base}/TRPG-Chat-linux-x64.AppImage`],
]
const rows = platforms.map(([id, title, description, label, url]) => `
      <section class="release" aria-labelledby="${id}">
        <div><h2 id="${id}">${title}</h2><p>${description}</p></div>
        ${url ? `<a class="download" href="${escapeAttribute(url)}" aria-label="${label}（${title}）" rel="noreferrer">${label}</a>` : '<p>暂未发布</p>'}
      </section>`).join('')
const note = base === privateBase || (!base && !configuredMac)
  ? '<p class="instructions">下载需要登录有对应仓库访问权限的 GitHub 账号。</p>'
  : ''
const html = readFileSync('index.html', 'utf8')
  .replace('__DOWNLOAD_ROWS__', () => rows)
  .replace('__DOWNLOAD_NOTE__', note)
mkdirSync('dist', { recursive: true })
writeFileSync('dist/index.html', html)
copyFileSync('portal.css', 'dist/portal.css')
