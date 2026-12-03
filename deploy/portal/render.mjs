import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'

const privateBase = 'https://github.com/trpg-chat/trpg-chat-deploy/releases/latest/download'
const defaultBase = 'https://github.com/trpg-chat/trpg-chat-desktop-client/releases/latest/download'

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

const configuredBase = process.env.DESKTOP_RELEASE_BASE_URL?.trim() || defaultBase
const configuredMac = process.env.DESKTOP_DOWNLOAD_URL?.trim()
const baseUrl = httpsUrl(configuredBase, 'DESKTOP_RELEASE_BASE_URL')
if (baseUrl.search || baseUrl.hash) {
  throw new Error('DESKTOP_RELEASE_BASE_URL cannot contain a query or fragment')
}
const base = baseUrl.href.replace(/\/$/, '')

const macUrl = configuredMac
  ? httpsUrl(configuredMac, 'DESKTOP_DOWNLOAD_URL').href
  : `${base}/TRPG-Chat-macos-arm64.zip`
const platforms = [
  ['macos', 'macOS · Apple 芯片', 'macOS 12 或更新版本', '下载 ZIP', macUrl],
  ['windows', 'Windows · x64', 'Windows 安装程序', '下载 EXE', `${base}/TRPG-Chat-windows-x64-setup.exe`],
  ['linux', 'Linux · x64', 'AppImage 下载后需授予执行权限', '下载 AppImage', `${base}/TRPG-Chat-linux-x64.AppImage`],
]
const rows = platforms
  .map(
    ([id, title, description, label, url]) => `
      <section class="release" aria-labelledby="${id}">
        <div><h2 id="${id}">${title}</h2><p>${description}</p></div>
        <a class="download" href="${escapeAttribute(url)}" aria-label="${label}（${title}）" rel="noreferrer">${label}</a>
      </section>`,
  )
  .join('')
const note = base === privateBase ? '<p class="instructions">下载需要登录有对应仓库访问权限的 GitHub 账号。</p>' : ''
const html = readFileSync('index.html', 'utf8')
  .replace('__DOWNLOAD_ROWS__', () => rows)
  .replace('__DOWNLOAD_NOTE__', note)
mkdirSync('dist', { recursive: true })
writeFileSync('dist/index.html', html)
copyFileSync('portal.css', 'dist/portal.css')
