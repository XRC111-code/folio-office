'use strict';

// Folio Office — Windows 便携版外壳。
// 界面本体是 Flutter 的 Web 产物，这里只负责：起一个只监听回环地址的静态服务、
// 开一个无边框感的原生窗口、把「保存 / 下载」接到系统对话框。

const { app, BrowserWindow, Menu, shell, session, dialog } = require('electron');
const http = require('http');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, 'web');
const ICON = path.join(__dirname, 'assets', 'icon.png');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.map': 'application/json; charset=utf-8',
  '.bin': 'application/octet-stream',
};

// 只绑定 127.0.0.1 的随机端口，外网与其他进程都访问不到。
function startServer() {
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      let pathname;
      try {
        pathname = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname);
      } catch (_) {
        res.writeHead(400);
        res.end('bad request');
        return;
      }
      if (pathname === '/' || pathname === '') pathname = '/index.html';

      const file = path.normalize(path.join(ROOT, pathname));
      if (!file.startsWith(ROOT)) {
        res.writeHead(403);
        res.end('forbidden');
        return;
      }

      fs.readFile(file, (err, data) => {
        if (err) {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
          res.end('404');
          return;
        }
        res.writeHead(200, {
          'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
          'Cache-Control': 'no-store',
        });
        res.end(data);
      });
    });
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => resolve(server.address().port));
  });
}

let mainWindow = null;

async function createWindow() {
  const port = await startServer();

  mainWindow = new BrowserWindow({
    width: 1320,
    height: 860,
    minWidth: 900,
    minHeight: 620,
    backgroundColor: '#F3F5F9',
    title: 'Folio Office',
    icon: ICON,
    show: false,
    autoHideMenuBar: true,
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
    },
  });

  mainWindow.once('ready-to-show', () => {
    mainWindow.show();
    mainWindow.focus();
  });

  // 页面标题交给应用自己控制，避免被 Chromium 的默认标题覆盖。
  mainWindow.on('page-title-updated', (event) => event.preventDefault());

  // 站内不应出现新窗口；外部链接交给系统浏览器。
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/i.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });

  await mainWindow.loadURL(`http://127.0.0.1:${port}/`);
  mainWindow.on('closed', () => {
    mainWindow = null;
  });
}

// 单实例：第二次双击时把已有窗口拉到前面。
if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (!mainWindow) return;
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.focus();
  });

  app.whenReady().then(async () => {
    Menu.setApplicationMenu(null);

    // 下载（另存为 docx / xlsx / pptx 等）走系统保存对话框，默认落到「下载」目录。
    session.defaultSession.on('will-download', (event, item) => {
      item.on('done', (_e, state) => {
        if (state === 'completed' && mainWindow) {
          const name = item.getFilename();
          dialog
            .showMessageBox(mainWindow, {
              type: 'info',
              title: '保存完成',
              message: `${name} 已保存`,
              detail: `位置：${path.dirname(item.getSavePath())}`,
              buttons: ['打开所在文件夹', '知道了'],
              defaultId: 1,
              cancelId: 1,
              noLink: true,
            })
            .then(({ response }) => {
              if (response === 0) shell.showItemInFolder(item.getSavePath());
            });
        }
      });
    });

    await createWindow();

    app.on('activate', () => {
      if (BrowserWindow.getAllWindows().length === 0) createWindow();
    });
  });

  app.on('window-all-closed', () => {
    app.quit();
  });
}
