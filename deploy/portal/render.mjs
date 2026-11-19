import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'

const configuredUrl = process.env.DESKTOP_DOWNLOAD_URL?.trim()
const previewUrl = 'https://github.com/trpg-chat/trpg-chat-desktop/releases/download/v0.1.0/TRPG-Chat-0.1.0-macos-arm64.zip'
const url = new URL(configuredUrl || previewUrl)
if (url.protocol !== 'https:' || url.username || url.password) {
  throw new Error('DESKTOP_DOWNLOAD_URL must be an HTTPS URL without credentials')
}

const href = url.href.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
const note = configuredUrl ? '' : '<p class="download-note">预发行版。下载需要登录有仓库访问权限的 GitHub 账号。</p>'
const html = readFileSync('index.html', 'utf8')
  .replace('__DOWNLOAD_URL__', () => href)
  .replace('__DOWNLOAD_NOTE__', note)
mkdirSync('dist', { recursive: true })
writeFileSync('dist/index.html', html)
copyFileSync('portal.css', 'dist/portal.css')
