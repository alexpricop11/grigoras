const { app, BrowserWindow, screen, ipcMain } = require('electron');

let mainWindow;

function createWindow() {
  const primaryDisplay = screen.getPrimaryDisplay();
  const { width, height } = primaryDisplay.workAreaSize;

  mainWindow = new BrowserWindow({
    width: 320,
    height: 360,
    x: width - 340,
    y: height - 380,
    transparent: true,
    frame: false,
    alwaysOnTop: true,
    resizable: false,
    hasShadow: false,
    webPreferences: {
      nodeIntegration: true,
      contextIsolation: false
    }
  });

  mainWindow.loadFile('index.html');

  // Permite mutarea ferestrei prin Drag & Drop
  ipcMain.on('move-window', (event, { x, y }) => {
    if (mainWindow) {
      const currentPos = mainWindow.getPosition();
      mainWindow.setPosition(currentPos[0] + x, currentPos[1] + y);
    }
  });
}

app.whenReady().then(createWindow);

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});