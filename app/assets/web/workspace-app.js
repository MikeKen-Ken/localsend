(function () {
  var BASE_API = '/api/localsend/v2/workspace';
  var CHUNK_SIZE = 8 * 1024 * 1024;
  var MAX_CONCURRENT_FILES = 2;
  var token = getQueryParam('token');

  var I18N = {
    zh: {
      brand: 'PulseDrop 双向空间',
      connecting: '正在连接…',
      connected: '实时已连接',
      reconnecting: '重连中…',
      closed: '会话已关闭',
      expired: '链接已过期',
      invalid: '链接无效或已关闭',
      pinTitle: '需要输入 PIN 密码',
      pinPlaceholder: '输入 PIN',
      unlock: '解锁',
      wrongPin: 'PIN 错误，请重试',
      tooManyPin: 'PIN 错误次数过多，已锁定',
      uploadTitle: '发送到电脑（8 MB 分片续传）',
      devicePlaceholder: '我的设备名',
      dropHint: '选择相册、任意文件或拖入文件（支持 8 MB 断点续传）',
      pickMedia: '相册照片 / 视频',
      pickFiles: '选择任意文件',
      cancel: '取消上传',
      clear: '清空',
      sendFiles: '开始发送',
      queued: '待发送',
      sending: '传输中',
      finished: '已写入电脑',
      failed: '失败',
      uploadOk: '全部文件已安全写入电脑！',
      uploadCanceled: '上传已取消',
      waitingApproval: '等待电脑端确认接收…',
      uploadDeclined: '电脑端已拒绝接收该次上传',
      sharedTitle: '电脑分享的文件',
      downloadZip: '一键打包下载 (ZIP)',
      download: '下载',
      downloadedCount: '已下载 {n} 次',
      noShared: '电脑端暂未分享文件',
      clipTitle: '实时剪贴板互传',
      clipAutoOn: '自动写入电脑剪贴板',
      clipPlaceholder: '粘贴验证码、链接或文本发送到电脑…',
      clipSend: '推送到电脑',
      clipEmpty: '暂无剪贴板消息',
      fromHost: '来自电脑',
      fromPhone: '来自手机',
      copy: '复制',
      copied: '已复制到剪贴板',
      open: '打开',
      expiresIn: '剩余 {time}',
      noExpiry: '手动关闭前有效',
      retryFailed: '仅重试失败项',
      reconnect: '重新连接',
      tabUpload: '发送',
      tabShared: '文件',
      tabClipboard: '剪贴板',
      pasteHint: '支持直接粘贴截图或文件 (Ctrl+V)'
    },
    en: {
      brand: 'PulseDrop Workspace',
      connecting: 'Connecting…',
      connected: 'Live Connected',
      reconnecting: 'Reconnecting…',
      closed: 'Session closed',
      expired: 'Link expired',
      invalid: 'Link invalid or closed',
      pinTitle: 'PIN Required',
      pinPlaceholder: 'Enter PIN',
      unlock: 'Unlock',
      wrongPin: 'Invalid PIN, please retry',
      tooManyPin: 'Too many incorrect PIN attempts',
      uploadTitle: 'Send to PC (8 MB Resumable)',
      devicePlaceholder: 'Device name',
      dropHint: 'Pick photos, any files, or drop here (8 MB chunked resume)',
      pickMedia: 'Photos / Videos',
      pickFiles: 'Any Files',
      cancel: 'Cancel',
      clear: 'Clear',
      sendFiles: 'Send Files',
      queued: 'Queued',
      sending: 'Uploading',
      finished: 'Saved on PC',
      failed: 'Failed',
      uploadOk: 'All files saved to PC!',
      uploadCanceled: 'Upload canceled',
      waitingApproval: 'Waiting for PC confirmation…',
      uploadDeclined: 'PC declined the upload',
      sharedTitle: 'Files from PC',
      downloadZip: 'Download all (ZIP)',
      download: 'Download',
      downloadedCount: 'Downloaded {n}x',
      noShared: 'No files shared from PC yet.',
      clipTitle: 'Live Clipboard',
      clipAutoOn: 'Auto-write PC clipboard',
      clipPlaceholder: 'Paste 2FA code, URL, or text to send to PC…',
      clipSend: 'Push to PC',
      clipEmpty: 'No clipboard messages yet.',
      fromHost: 'From PC',
      fromPhone: 'From Phone',
      copy: 'Copy',
      copied: 'Copied to clipboard',
      open: 'Open',
      expiresIn: 'Expires {time}',
      noExpiry: 'Active until closed',
      retryFailed: 'Retry failed',
      reconnect: 'Reconnect',
      tabUpload: 'Send',
      tabShared: 'Files',
      tabClipboard: 'Clipboard',
      pasteHint: 'Paste screenshot or files (Ctrl+V)'
    }
  };

  function safeStorageGet(key) {
    try { return localStorage.getItem(key); } catch (e) { return null; }
  }

  function safeStorageSet(key, val) {
    try { localStorage.setItem(key, val); } catch (e) {}
  }

  var state = {
    lang: (safeStorageGet('pd_ws_lang') || ((navigator.language || '').toLowerCase().indexOf('zh') === 0 ? 'zh' : 'en')),
    manualLang: safeStorageGet('pd_ws_lang_manual') === '1',
    serverI18n: null,
    i18nVersion: 0,
    theme: safeStorageGet('pd_ws_theme') || safeStorageGet('pd_theme') || (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'),
    pin: getQueryParam('pin') || '',
    info: null,
    locked: false,
    autoAcceptUploads: true,
    sharedFiles: [],
    receivedFiles: [],
    clipboardEntries: [],
    uploadQueue: [],
    batchStartTimeMs: 0,
    sseState: 'connecting',
    sseProbing: false,
    isBusy: false,
    canceled: false,
    activeXhrs: [],
    activeFileMetas: {},
    sse: null,
    expiresAtMs: null,
    clockOffsetMs: 0,
    countdownTimer: null,
    activeMobileTab: 'upload',
    unreadShared: false,
    unreadClipboard: false
  };

  var sharedRowCache = {};
  var clipRowCache = {};

  var el = {
    brandTitle: document.getElementById('brand-title'),
    langBtn: document.getElementById('lang-btn'),
    themeBtn: document.getElementById('theme-btn'),
    banner: document.getElementById('status-banner'),
    hostCard: document.getElementById('host-card'),
    avatarWrap: document.getElementById('avatar-wrap'),
    hostName: document.getElementById('host-name'),
    sseBadge: document.getElementById('sse-badge'),
    reconnectBtn: document.getElementById('reconnect-btn'),
    expiryBadge: document.getElementById('expiry-badge'),
    pinCard: document.getElementById('pin-card'),
    pinTitle: document.getElementById('pin-title'),
    pinInput: document.getElementById('pin-input'),
    pinSubmitBtn: document.getElementById('pin-submit-btn'),
    panels: document.getElementById('workspace-panels'),
    mobileTabs: document.getElementById('mobile-tabs'),
    tabUploadBtn: document.getElementById('tab-upload-btn'),
    tabSharedBtn: document.getElementById('tab-shared-btn'),
    tabClipboardBtn: document.getElementById('tab-clipboard-btn'),
    tabUploadLabel: document.getElementById('tab-upload-label'),
    tabSharedLabel: document.getElementById('tab-shared-label'),
    tabClipboardLabel: document.getElementById('tab-clipboard-label'),
    tabDotShared: document.getElementById('tab-dot-shared'),
    tabDotClipboard: document.getElementById('tab-dot-clipboard'),
    uploadTitle: document.getElementById('upload-title'),
    senderNameInput: document.getElementById('sender-name-input'),
    dropzone: document.getElementById('dropzone'),
    dropHint: document.getElementById('drop-hint'),
    pasteHint: document.getElementById('paste-hint'),
    pickMediaBtn: document.getElementById('pick-media-btn'),
    pickFilesBtn: document.getElementById('pick-files-btn'),
    mediaInput: document.getElementById('media-input'),
    fileInput: document.getElementById('file-input'),
    uploadControls: document.getElementById('upload-controls'),
    uploadSummary: document.getElementById('upload-summary'),
    cancelUploadBtn: document.getElementById('cancel-upload-btn'),
    retryFailedBtn: document.getElementById('retry-failed-btn'),
    clearQueueBtn: document.getElementById('clear-queue-btn'),
    startUploadBtn: document.getElementById('start-upload-btn'),
    uploadList: document.getElementById('upload-list'),
    sharedTitle: document.getElementById('shared-title'),
    downloadZipBtn: document.getElementById('download-zip-btn'),
    sharedList: document.getElementById('shared-list'),
    clipTitle: document.getElementById('clip-title'),
    clipAutoBadge: document.getElementById('clip-auto-badge'),
    clipInput: document.getElementById('clip-input'),
    clipSendBtn: document.getElementById('clip-send-btn'),
    clipList: document.getElementById('clip-list')
  };

  function getQueryParam(name) {
    var search = location.search ? location.search.slice(1).split('&') : [];
    for (var i = 0; i < search.length; i++) {
      var parts = search[i].split('=');
      if (parts[0] === name && parts.length > 1) {
        return decodeURIComponent(parts.slice(1).join('='));
      }
    }
    return '';
  }

  function tr(key) {
    if (!state.manualLang && state.serverI18n && state.serverI18n[key]) {
      return state.serverI18n[key];
    }
    return (I18N[state.lang] && I18N[state.lang][key]) ||
      (state.serverI18n && state.serverI18n[key]) ||
      I18N.en[key] ||
      key;
  }

  function buildUrl(path, params) {
    var q = [];
    if (token) q.push('token=' + encodeURIComponent(token));
    if (state.pin) q.push('pin=' + encodeURIComponent(state.pin));
    if (params) {
      for (var k in params) {
        if (Object.prototype.hasOwnProperty.call(params, k) && params[k] !== null && params[k] !== undefined && params[k] !== '') {
          q.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k]));
        }
      }
    }
    return path + (q.length ? '?' + q.join('&') : '');
  }

  function safeJsonParse(text) {
    try {
      return text ? JSON.parse(text) : {};
    } catch (e) {
      return null;
    }
  }

  function applyThemeAndLang() {
    document.documentElement.setAttribute('data-theme', state.theme);
    el.langBtn.textContent = state.lang === 'zh' ? 'EN' : '中文';
    el.brandTitle.textContent = tr('brand');
    el.sseBadge.textContent = tr(state.sseState || 'connecting');
    if (el.reconnectBtn) el.reconnectBtn.textContent = tr('reconnect');
    el.pinTitle.textContent = tr('pinTitle');
    el.pinInput.placeholder = tr('pinPlaceholder');
    el.pinSubmitBtn.textContent = tr('unlock');
    if (el.tabUploadLabel) el.tabUploadLabel.textContent = tr('tabUpload');
    if (el.tabSharedLabel) el.tabSharedLabel.textContent = tr('tabShared');
    if (el.tabClipboardLabel) el.tabClipboardLabel.textContent = tr('tabClipboard');
    el.uploadTitle.textContent = tr('uploadTitle');
    el.senderNameInput.placeholder = tr('devicePlaceholder');
    el.dropHint.textContent = tr('dropHint');
    if (el.pasteHint) el.pasteHint.textContent = tr('pasteHint');
    el.pickMediaBtn.textContent = tr('pickMedia');
    el.pickFilesBtn.textContent = tr('pickFiles');
    el.cancelUploadBtn.textContent = tr('cancel');
    if (el.retryFailedBtn) el.retryFailedBtn.textContent = tr('retryFailed');
    el.clearQueueBtn.textContent = tr('clear');
    el.startUploadBtn.textContent = tr('sendFiles');
    el.sharedTitle.textContent = tr('sharedTitle');
    el.downloadZipBtn.textContent = tr('downloadZip');
    el.clipTitle.textContent = tr('clipTitle');
    el.clipAutoBadge.textContent = tr('clipAutoOn');
    el.clipInput.placeholder = tr('clipPlaceholder');
    el.clipSendBtn.textContent = tr('clipSend');
    state.i18nVersion += 1;
    renderSharedList();
    renderClipboardList();
    renderUploadList();
  }

  function showBanner(type, text) {
    if (!text) {
      el.banner.className = 'banner';
      el.banner.textContent = '';
      return;
    }
    el.banner.className = 'banner show ' + type;
    el.banner.textContent = text;
  }

  function formatBytes(bytes) {
    if (bytes < 1024) return bytes + ' B';
    if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + ' KB';
    if (bytes < 1024 * 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    return (bytes / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
  }

  function formatDuration(ms) {
    if (ms <= 0) return '00:00';
    var total = Math.ceil(ms / 1000);
    var h = Math.floor(total / 3600);
    var m = Math.floor((total % 3600) / 60);
    var s = total % 60;
    var mm = (m < 10 ? '0' : '') + m;
    var ss = (s < 10 ? '0' : '') + s;
    return h > 0 ? (h + ':' + mm + ':' + ss) : (mm + ':' + ss);
  }

  function copyTextCompat(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () {
        showBanner('ok', tr('copied'));
      }).catch(function () {
        fallbackCopy(text);
      });
      return;
    }
    fallbackCopy(text);
  }

  function fallbackCopy(text) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.top = '-9999px';
    document.body.appendChild(ta);
    ta.focus();
    ta.select();
    ta.setSelectionRange(0, ta.value.length);
    var copiedOk = false;
    try {
      copiedOk = document.execCommand('copy');
    } catch (e) {}
    document.body.removeChild(ta);
    if (copiedOk) {
      showBanner('ok', tr('copied'));
    }
  }

  function setMobileTab(tab) {
    state.activeMobileTab = tab;
    document.documentElement.setAttribute('data-mobile-tab', tab);
    if (el.tabUploadBtn) el.tabUploadBtn.classList.toggle('is-active', tab === 'upload');
    if (el.tabSharedBtn) el.tabSharedBtn.classList.toggle('is-active', tab === 'shared');
    if (el.tabClipboardBtn) el.tabClipboardBtn.classList.toggle('is-active', tab === 'clipboard');
    if (tab === 'shared') {
      state.unreadShared = false;
      if (el.tabDotShared) el.tabDotShared.classList.add('is-hidden');
    } else if (tab === 'clipboard') {
      state.unreadClipboard = false;
      if (el.tabDotClipboard) el.tabDotClipboard.classList.add('is-hidden');
    }
  }

  function updateCountdown() {
    if (!state.expiresAtMs) {
      el.expiryBadge.textContent = tr('noExpiry');
      return;
    }
    var remaining = state.expiresAtMs - (Date.now() + state.clockOffsetMs);
    if (remaining <= 0) {
      el.expiryBadge.textContent = '00:00';
      lockWorkspace(tr('expired'));
      return;
    }
    el.expiryBadge.textContent = tr('expiresIn').replace('{time}', formatDuration(remaining));
  }

  function showPinPrompt(message) {
    state.locked = true;
    el.panels.classList.add('is-hidden');
    el.pinCard.classList.remove('is-hidden');
    if (el.reconnectBtn) el.reconnectBtn.classList.add('is-hidden');
    if (state.sse) {
      state.sse.close();
      state.sse = null;
    }
    if (message) {
      showBanner('err', message);
    }
  }

  function lockWorkspace(msg) {
    state.locked = true;
    el.panels.classList.add('is-hidden');
    el.pinCard.classList.add('is-hidden');
    if (el.reconnectBtn) el.reconnectBtn.classList.add('is-hidden');
    el.sseBadge.className = 'pill err';
    el.sseBadge.textContent = tr('closed');
    showBanner('err', msg);
    if (state.sse) {
      state.sse.close();
      state.sse = null;
    }
    if (state.countdownTimer) {
      clearInterval(state.countdownTimer);
      state.countdownTimer = null;
    }
  }

  function renderAvatar(info) {
    var alias = info.hostAlias || 'P';
    el.avatarWrap.innerHTML = '';
    if (info.avatarUrl) {
      var img = document.createElement('img');
      img.src = info.avatarUrl;
      img.className = 'avatar';
      img.alt = alias;
      img.addEventListener('error', function () {
        el.avatarWrap.textContent = alias.charAt(0).toUpperCase();
      });
      el.avatarWrap.appendChild(img);
    } else {
      el.avatarWrap.textContent = alias.charAt(0).toUpperCase();
    }
  }

  function ingestServerI18n(data) {
    if (data && data.i18n && typeof data.i18n === 'object') {
      state.serverI18n = data.i18n;
      applyThemeAndLang();
    }
  }

  function fetchInfo() {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', buildUrl(BASE_API + '/info'), true);
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      if (xhr.status === 401) {
        showPinPrompt(tr('wrongPin'));
        return;
      }
      if (xhr.status === 429) {
        showPinPrompt(tr('tooManyPin'));
        return;
      }
      if (xhr.status !== 200) {
        var err = {};
        try { err = JSON.parse(xhr.responseText || '{}'); } catch (e) {}
        lockWorkspace(err.reason === 'expired' ? tr('expired') : tr('invalid'));
        return;
      }

      var data = safeJsonParse(xhr.responseText);
      if (!data) {
        lockWorkspace(tr('invalid'));
        return;
      }
      state.info = data;
      state.autoAcceptUploads = data.autoAcceptUploads !== false;
      state.expiresAtMs = data.expiresAtMs || null;
      state.clockOffsetMs = data.serverNowMs ? (data.serverNowMs - Date.now()) : 0;

      ingestServerI18n(data);

      el.hostCard.classList.remove('is-hidden');
      el.hostName.textContent = data.hostAlias || 'PulseDrop';
      renderAvatar(data);

      if (!state.countdownTimer) {
        updateCountdown();
        state.countdownTimer = setInterval(updateCountdown, 1000);
      }

      if (data.locked) {
        showPinPrompt('');
        return;
      }

      state.locked = false;
      el.pinCard.classList.add('is-hidden');
      el.panels.classList.remove('is-hidden');
      showBanner('', '');

      if (data.autoCopyClipboard) {
        el.clipAutoBadge.classList.remove('is-hidden');
      } else {
        el.clipAutoBadge.classList.add('is-hidden');
      }
      state.sharedFiles = data.sharedFiles || [];
      state.receivedFiles = data.receivedFiles || [];
      state.clipboardEntries = data.clipboardEntries || [];
      renderSharedList();
      renderClipboardList();
      connectSse();
    };
    xhr.send();
  }

  function probeWorkspaceAfterSseError() {
    if (state.sseProbing || state.locked) return;
    state.sseProbing = true;
    var xhr = new XMLHttpRequest();
    xhr.open('GET', buildUrl(BASE_API + '/info'), true);
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      state.sseProbing = false;

      if (xhr.status === 401) {
        showPinPrompt(tr('wrongPin'));
        return;
      }
      if (xhr.status === 429) {
        showPinPrompt(tr('tooManyPin'));
        return;
      }
      if (xhr.status === 403 || xhr.status === 404) {
        var err = safeJsonParse(xhr.responseText) || {};
        lockWorkspace(err.reason === 'expired' ? tr('expired') : tr('invalid'));
        return;
      }
      if (xhr.status === 200) {
        var data = safeJsonParse(xhr.responseText);
        if (data && data.locked) {
          showPinPrompt('');
          return;
        }
      }
      if (el.reconnectBtn) {
        el.reconnectBtn.classList.remove('is-hidden');
      }
    };
    xhr.send();
  }

  function connectSse() {
    if (state.sse) {
      state.sse.close();
      state.sse = null;
    }
    if (!window.EventSource) return;

    state.sseState = 'connecting';
    el.sseBadge.className = 'pill warn';
    el.sseBadge.textContent = tr('connecting');
    if (el.reconnectBtn) el.reconnectBtn.classList.add('is-hidden');

    var es = new EventSource(buildUrl(BASE_API + '/events'));
    state.sse = es;

    es.onopen = function () {
      state.sseState = 'connected';
      el.sseBadge.className = 'pill ok';
      el.sseBadge.textContent = tr('connected');
      if (el.reconnectBtn) el.reconnectBtn.classList.add('is-hidden');
    };

    es.addEventListener('init', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        state.autoAcceptUploads = d.autoAcceptUploads !== false;
        state.sharedFiles = d.sharedFiles || [];
        state.receivedFiles = d.receivedFiles || [];
        state.clipboardEntries = d.clipboardEntries || [];
        if (d.i18n) ingestServerI18n(d);
        if (d.autoCopyClipboard) {
          el.clipAutoBadge.classList.remove('is-hidden');
        } else {
          el.clipAutoBadge.classList.add('is-hidden');
        }
        renderSharedList();
        renderClipboardList();
      } catch (e) {}
    });

    es.addEventListener('shared_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        state.sharedFiles = d.sharedFiles || [];
        renderSharedList();
        if (state.activeMobileTab !== 'shared') {
          state.unreadShared = true;
          if (el.tabDotShared) el.tabDotShared.classList.remove('is-hidden');
        }
      } catch (e) {}
    });

    es.addEventListener('received_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        if (d.mode === 'delta' && d.item && d.item.id) {
          var foundIdx = -1;
          for (var i = 0; i < state.receivedFiles.length; i++) {
            if (state.receivedFiles[i].id === d.item.id) {
              foundIdx = i;
              break;
            }
          }
          if (foundIdx >= 0) {
            state.receivedFiles[foundIdx] = d.item;
          } else {
            state.receivedFiles.unshift(d.item);
          }
        } else if (Array.isArray(d.receivedFiles)) {
          state.receivedFiles = d.receivedFiles;
        }
      } catch (e) {}
    });

    es.addEventListener('clients_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        if (state.info && typeof d.connectedCount === 'number') {
          state.info.connectedCount = d.connectedCount;
        }
      } catch (e) {}
    });

    es.addEventListener('clipboard_updated', function (evt) {
      try {
        var d = JSON.parse(evt.data);
        if (d.mode === 'delta' && d.entry) {
          prependClipboardEntryUnique(d.entry);
        } else if (Array.isArray(d.clipboardEntries)) {
          state.clipboardEntries = d.clipboardEntries;
        }
        renderClipboardList();
        if (state.activeMobileTab !== 'clipboard') {
          state.unreadClipboard = true;
          if (el.tabDotClipboard) el.tabDotClipboard.classList.remove('is-hidden');
        }
      } catch (e) {}
    });

    es.addEventListener('session_closed', function () {
      state.sseState = 'closed';
      lockWorkspace(tr('closed'));
    });

    es.onerror = function () {
      if (state.sse) {
        state.sseState = 'reconnecting';
        el.sseBadge.className = 'pill warn';
        el.sseBadge.textContent = tr('reconnecting');
        probeWorkspaceAfterSseError();
      }
    };
  }

  function clearDomChildrenExceptEmpty(container) {
    container.innerHTML = '';
  }

  function renderSharedList() {
    var files = state.sharedFiles || [];
    if (files.length === 0) {
      sharedRowCache = {};
      el.downloadZipBtn.classList.add('is-hidden');
      clearDomChildrenExceptEmpty(el.sharedList);
      var empty = document.createElement('div');
      empty.className = 'muted-empty';
      empty.textContent = tr('noShared');
      el.sharedList.appendChild(empty);
      return;
    }

    el.downloadZipBtn.classList.remove('is-hidden');
    el.downloadZipBtn.href = buildUrl(BASE_API + '/download-zip');

    // Remove stale empty placeholder if present
    var firstChild = el.sharedList.firstChild;
    if (firstChild && firstChild.className === 'muted-empty') {
      el.sharedList.removeChild(firstChild);
    }

    var seen = {};
    for (var i = 0; i < files.length; i++) {
      var item = files[i];
      seen[item.id] = true;
      var sig = item.fileName + '|' + item.size + '|' + (item.downloadCount || 0) + '|' + state.i18nVersion;
      var cached = sharedRowCache[item.id];
      if (!cached) {
        var row = document.createElement('div');
        row.className = 'item-row';
        row.setAttribute('data-item-id', item.id);

        var top = document.createElement('div');
        top.className = 'item-top';

        var nameEl = document.createElement('div');
        nameEl.className = 'item-name';

        var dlBtn = document.createElement('a');
        dlBtn.className = 'btn btn-sm';

        top.appendChild(nameEl);
        top.appendChild(dlBtn);
        row.appendChild(top);

        var meta = document.createElement('div');
        meta.className = 'item-meta';
        row.appendChild(meta);

        cached = { row: row, nameEl: nameEl, dlBtn: dlBtn, metaEl: meta, sig: '' };
        sharedRowCache[item.id] = cached;
      }

      if (cached.sig !== sig) {
        cached.nameEl.textContent = item.fileName;
        cached.dlBtn.textContent = tr('download');
        cached.dlBtn.href = buildUrl(BASE_API + '/download', { fileId: item.id });
        var countText = item.downloadCount > 0 ? ' · ' + tr('downloadedCount').replace('{n}', item.downloadCount) : '';
        cached.metaEl.textContent = formatBytes(item.size) + countText;
        cached.sig = sig;
      }

      var currentAtIdx = el.sharedList.childNodes[i];
      if (currentAtIdx !== cached.row) {
        el.sharedList.insertBefore(cached.row, currentAtIdx || null);
      }
    }

    for (var key in sharedRowCache) {
      if (Object.prototype.hasOwnProperty.call(sharedRowCache, key) && !seen[key]) {
        if (sharedRowCache[key].row.parentNode === el.sharedList) {
          el.sharedList.removeChild(sharedRowCache[key].row);
        }
        delete sharedRowCache[key];
      }
    }
  }

  function renderClipboardList() {
    var entries = state.clipboardEntries || [];
    if (entries.length === 0) {
      clipRowCache = {};
      clearDomChildrenExceptEmpty(el.clipList);
      var empty = document.createElement('div');
      empty.className = 'muted-empty';
      empty.textContent = tr('clipEmpty');
      el.clipList.appendChild(empty);
      return;
    }

    var firstChild = el.clipList.firstChild;
    if (firstChild && firstChild.className === 'muted-empty') {
      el.clipList.removeChild(firstChild);
    }

    var seen = {};
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i];
      var entryId = entry.id || ('idx_' + i);
      seen[entryId] = true;
      var sig = (entry.fromHost ? '1' : '0') + '|' + (entry.senderLabel || '') + '|' + (entry.timestampMs || 0) + '|' + (entry.text || '') + '|' + (entry.isLink ? '1' : '0') + '|' + state.i18nVersion;
      var cached = clipRowCache[entryId];
      if (!cached) {
        var row = document.createElement('div');
        row.className = 'item-row';
        row.setAttribute('data-entry-id', entryId);

        var top = document.createElement('div');
        top.className = 'item-top';

        var meta = document.createElement('div');
        meta.className = 'item-meta';

        var btns = document.createElement('div');
        btns.className = 'btn-row';

        var openA = document.createElement('a');
        openA.className = 'btn btn-outline btn-sm is-hidden';
        openA.target = '_blank';
        openA.rel = 'noopener noreferrer';
        btns.appendChild(openA);

        var copyBtn = document.createElement('button');
        copyBtn.type = 'button';
        copyBtn.className = 'btn btn-outline btn-sm';
        (function (rowObj) {
          copyBtn.addEventListener('click', function () {
            copyTextCompat(rowObj.textValue || '');
          });
        })(row);
        btns.appendChild(copyBtn);

        top.appendChild(meta);
        top.appendChild(btns);
        row.appendChild(top);

        var p = document.createElement('p');
        p.className = 'clip-text';
        row.appendChild(p);

        cached = { row: row, metaEl: meta, openA: openA, copyBtn: copyBtn, p: p, sig: '' };
        clipRowCache[entryId] = cached;
      }

      if (cached.sig !== sig) {
        var dirLabel = entry.fromHost ? tr('fromHost') : tr('fromPhone');
        var timeStr = new Date(entry.timestampMs).toLocaleTimeString();
        cached.metaEl.textContent = dirLabel + ' · ' + (entry.senderLabel || '') + ' · ' + timeStr;
        cached.copyBtn.textContent = tr('copy');
        cached.row.textValue = entry.text;
        cached.p.textContent = entry.text;

        var trimmedClip = (entry.text || '').trim();
        if (entry.isLink && /^https?:\/\//i.test(trimmedClip)) {
          cached.openA.href = trimmedClip;
          cached.openA.textContent = tr('open');
          cached.openA.classList.remove('is-hidden');
        } else {
          cached.openA.classList.add('is-hidden');
        }
        cached.sig = sig;
      }

      var currentAtIdx = el.clipList.childNodes[i];
      if (currentAtIdx !== cached.row) {
        el.clipList.insertBefore(cached.row, currentAtIdx || null);
      }
    }

    for (var key in clipRowCache) {
      if (Object.prototype.hasOwnProperty.call(clipRowCache, key) && !seen[key]) {
        if (clipRowCache[key].row.parentNode === el.clipList) {
          el.clipList.removeChild(clipRowCache[key].row);
        }
        delete clipRowCache[key];
      }
    }
  }

  function prependClipboardEntryUnique(entry) {
    if (!entry || !entry.id) return;
    for (var i = 0; i < state.clipboardEntries.length; i++) {
      if (state.clipboardEntries[i].id === entry.id) {
        return;
      }
    }
    state.clipboardEntries.unshift(entry);
  }

  function sendClipboard() {
    var text = el.clipInput.value;
    if (!text || !text.trim()) return;

    var xhr = new XMLHttpRequest();
    xhr.open('POST', buildUrl(BASE_API + '/clipboard'), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      if (xhr.status === 200) {
        el.clipInput.value = '';
        var res = safeJsonParse(xhr.responseText);
        if (res && res.entry) {
          prependClipboardEntryUnique(res.entry);
          renderClipboardList();
        }
      } else {
        showBanner('err', 'Error (' + xhr.status + ')');
      }
    };
    xhr.send(JSON.stringify({
      senderName: el.senderNameInput.value.trim(),
      text: text
    }));
  }

  function addUploadFiles(fileList) {
    if (state.isBusy || !fileList || fileList.length === 0) return;
    for (var i = 0; i < fileList.length; i++) {
      state.uploadQueue.push({
        id: 'u_' + Date.now() + '_' + i + '_' + Math.random().toString(36).slice(2, 6),
        file: fileList[i],
        status: 'queue',
        loaded: 0,
        lastUiUpdateMs: 0,
        _dom: null
      });
    }
    renderUploadList();
  }

  function removeUploadItem(itemId) {
    if (state.isBusy) return;
    state.uploadQueue = state.uploadQueue.filter(function (it) {
      return it.id !== itemId;
    });
    renderUploadList();
  }

  function hasFailedUploadItems() {
    for (var i = 0; i < state.uploadQueue.length; i++) {
      if (state.uploadQueue[i].status === 'failed') return true;
    }
    return false;
  }

  function hasPendingUploadItems() {
    for (var i = 0; i < state.uploadQueue.length; i++) {
      if (state.uploadQueue[i].status !== 'finished') return true;
    }
    return false;
  }

  function updateUploadItemDom(item, force) {
    if (!item || !item._dom) {
      return;
    }
    var now = Date.now();
    if (!force && item.lastUiUpdateMs && (now - item.lastUiUpdateMs) < 80) {
      return;
    }
    item.lastUiUpdateMs = now;

    var statusText = tr(item.status);
    if (item.status === 'sending') {
      var pct = item.file.size > 0 ? Math.round((item.loaded / item.file.size) * 100) : 100;
      var batchLoaded = 0;
      for (var j = 0; j < state.uploadQueue.length; j++) {
        var q = state.uploadQueue[j];
        if (q.status === 'finished') batchLoaded += q.file.size;
        else if (q.status === 'sending') batchLoaded += (q.loaded || 0);
      }
      var elapsedSec = state.batchStartTimeMs > 0 ? Math.max(0.1, (now - state.batchStartTimeMs) / 1000) : 1;
      var speedStr = formatBytes(Math.round(batchLoaded / elapsedSec)) + '/s';
      statusText = tr('sending') + ' ' + pct + '% · ' + speedStr;
    }
    item._dom.metaEl.textContent = formatBytes(item.file.size) + ' · ' + statusText;

    if (item._dom.removeBtn) {
      if (!state.isBusy && item.status !== 'sending') {
        item._dom.removeBtn.classList.remove('is-hidden');
      } else {
        item._dom.removeBtn.classList.add('is-hidden');
      }
    }

    var showBar = item.status === 'sending' || item.status === 'finished';
    item._dom.trackEl.style.display = showBar ? '' : 'none';
    if (showBar) {
      var ratio = item.status === 'finished' ? 100 : (item.file.size > 0 ? Math.min(100, (item.loaded / item.file.size) * 100) : 100);
      item._dom.fillEl.style.width = ratio + '%';
    }
  }

  function renderUploadList() {
    el.uploadList.innerHTML = '';
    if (state.uploadQueue.length === 0) {
      el.uploadControls.classList.add('is-hidden');
      return;
    }
    el.uploadControls.classList.remove('is-hidden');
    if (state.isBusy) {
      el.cancelUploadBtn.classList.remove('is-hidden');
    } else {
      el.cancelUploadBtn.classList.add('is-hidden');
    }
    if (el.retryFailedBtn) {
      if (!state.isBusy && hasFailedUploadItems()) {
        el.retryFailedBtn.classList.remove('is-hidden');
      } else {
        el.retryFailedBtn.classList.add('is-hidden');
      }
    }
    el.clearQueueBtn.disabled = state.isBusy;
    el.startUploadBtn.disabled = state.isBusy || !hasPendingUploadItems();

    var totalBytes = 0;
    for (var i = 0; i < state.uploadQueue.length; i++) {
      var item = state.uploadQueue[i];
      totalBytes += item.file.size;

      var row = document.createElement('div');
      row.className = 'item-row';

      var top = document.createElement('div');
      top.className = 'item-top';

      var nameEl = document.createElement('div');
      nameEl.className = 'item-name';
      nameEl.textContent = item.file.name;

      var right = document.createElement('div');
      right.className = 'item-right';

      var metaEl = document.createElement('div');
      metaEl.className = 'item-meta';

      var removeBtn = document.createElement('button');
      removeBtn.type = 'button';
      removeBtn.className = 'btn btn-outline btn-sm upload-remove-btn';
      removeBtn.textContent = '×';
      (function (id) {
        removeBtn.addEventListener('click', function () {
          removeUploadItem(id);
        });
      })(item.id);

      right.appendChild(metaEl);
      right.appendChild(removeBtn);

      top.appendChild(nameEl);
      top.appendChild(right);
      row.appendChild(top);

      var track = document.createElement('div');
      track.className = 'progress-track';
      var fill = document.createElement('div');
      fill.className = 'progress-fill';
      track.appendChild(fill);
      row.appendChild(track);

      item._dom = { row: row, metaEl: metaEl, removeBtn: removeBtn, trackEl: track, fillEl: fill };
      updateUploadItemDom(item, true);
      el.uploadList.appendChild(row);
    }

    el.uploadSummary.textContent = state.uploadQueue.length + ' · ' + formatBytes(totalBytes);
  }

  function trackXhr(xhr) {
    state.activeXhrs.push(xhr);
  }

  function untrackXhr(xhr) {
    var idx = state.activeXhrs.indexOf(xhr);
    if (idx >= 0) {
      state.activeXhrs.splice(idx, 1);
    }
  }

  function startUploads(retryFailedOnly) {
    if (state.isBusy || state.uploadQueue.length === 0) return;
    var pendingItems = [];
    for (var p = 0; p < state.uploadQueue.length; p++) {
      var candidate = state.uploadQueue[p];
      if (candidate.status === 'finished') {
        continue;
      }
      if (retryFailedOnly && candidate.status !== 'failed') {
        continue;
      }
      if (candidate.status === 'failed') {
        candidate.serverId = null;
        candidate.fileToken = null;
        candidate._needsResumeProbe = false;
      }
      candidate.status = 'queue';
      candidate.loaded = 0;
      pendingItems.push(candidate);
    }
    if (pendingItems.length === 0) {
      if (!retryFailedOnly) {
        state.uploadQueue = [];
        renderUploadList();
      }
      return;
    }

    state.isBusy = true;
    state.canceled = false;
    state.batchStartTimeMs = Date.now();
    renderUploadList();
    if (!state.autoAcceptUploads) {
      showBanner('warn', tr('waitingApproval'));
    }

    var toInit = [];
    for (var k = 0; k < pendingItems.length; k++) {
      if (!pendingItems[k].serverId || !pendingItems[k].fileToken) {
        toInit.push(pendingItems[k]);
      }
    }

    if (toInit.length === 0) {
      runUploadWorkers(pendingItems, CHUNK_SIZE);
      return;
    }

    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/upload/init'), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);
      if (state.canceled) {
        finishUploadBatch('warn', tr('uploadCanceled'));
        return;
      }
      if (xhr.status !== 200) {
        var errJson = safeJsonParse(xhr.responseText);
        if (xhr.status === 403 && errJson && errJson.reason === 'rejected') {
          finishUploadBatch('err', tr('uploadDeclined'));
          return;
        }
        finishUploadBatch('err', 'Init failed (' + xhr.status + ')');
        return;
      }
      var res = safeJsonParse(xhr.responseText);
      if (!res || !res.files) {
        finishUploadBatch('err', tr('failed'));
        return;
      }
      if (!state.autoAcceptUploads) {
        showBanner('', '');
      }
      var tokens = res.files || {};
      var chunkSize = res.chunkSize || CHUNK_SIZE;
      var serverIds = Object.keys(tokens);
      for (var i = 0; i < toInit.length && i < serverIds.length; i++) {
        toInit[i].serverId = serverIds[i];
        toInit[i].fileToken = tokens[serverIds[i]];
      }
      runUploadWorkers(pendingItems, chunkSize);
    };
    xhr.send(JSON.stringify({
      senderName: el.senderNameInput.value.trim(),
      files: toInit.map(function (it) {
        return { fileName: it.file.name, size: it.file.size };
      })
    }));
  }

  function runUploadWorkers(items, chunkSize) {
    var cursor = 0;
    var activeWorkers = 0;
    var anyFailed = false;
    var concurrency = Math.min(MAX_CONCURRENT_FILES, items.length);

    function checkDone() {
      if (activeWorkers > 0) return;
      if (state.canceled) {
        finishUploadBatch('warn', tr('uploadCanceled'));
        return;
      }
      if (anyFailed || hasFailedUploadItems()) {
        finishUploadBatch('err', tr('failed'));
        return;
      }
      if (!hasPendingUploadItems()) {
        state.uploadQueue = [];
        finishUploadBatch('ok', tr('uploadOk'));
      } else {
        finishUploadBatch('ok', tr('uploadOk'));
      }
    }

    function next() {
      if (state.canceled || cursor >= items.length) {
        checkDone();
        return;
      }
      var item = items[cursor++];
      activeWorkers++;
      item.status = 'sending';
      item.loaded = 0;
      state.activeFileMetas[item.serverId] = { fileId: item.serverId, fileToken: item.fileToken };
      updateUploadItemDom(item, true);

      function startFrom(startOffset) {
        uploadChunkWithResume(item, startOffset, chunkSize, 0, function (ok) {
          if (!ok) {
            item.status = 'failed';
            delete state.activeFileMetas[item.serverId];
            anyFailed = true;
            updateUploadItemDom(item, true);
            activeWorkers--;
            next();
            return;
          }
          finalizeChunkedFile(item, function (finOk) {
            delete state.activeFileMetas[item.serverId];
            if (!finOk) {
              item.status = 'failed';
              anyFailed = true;
            } else {
              item.status = 'finished';
              item.loaded = item.file.size;
            }
            updateUploadItemDom(item, true);
            activeWorkers--;
            next();
          });
        });
      }

      if (item._needsResumeProbe) {
        item._needsResumeProbe = false;
        queryStatusAndResume(item, chunkSize, 0, function (ok) {
          if (!ok) {
            item.status = 'failed';
            delete state.activeFileMetas[item.serverId];
            anyFailed = true;
            updateUploadItemDom(item, true);
            activeWorkers--;
            next();
            return;
          }
          finalizeChunkedFile(item, function (finOk) {
            delete state.activeFileMetas[item.serverId];
            if (!finOk) {
              item.status = 'failed';
              anyFailed = true;
            } else {
              item.status = 'finished';
              item.loaded = item.file.size;
            }
            updateUploadItemDom(item, true);
            activeWorkers--;
            next();
          });
        });
      } else {
        startFrom(0);
      }
    }

    for (var w = 0; w < concurrency; w++) {
      next();
    }
  }

  function uploadChunkWithResume(item, offset, chunkSize, retries, done) {
    if (state.canceled) { done(false); return; }
    if (offset >= item.file.size) { done(true); return; }

    var end = Math.min(offset + chunkSize, item.file.size);
    var slice = item.file.slice(offset, end);

    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/upload/chunk', {
      fileId: item.serverId,
      fileToken: item.fileToken,
      offset: offset
    }), true);
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');

    xhr.upload.onprogress = function (evt) {
      if (!evt.lengthComputable) return;
      item.loaded = offset + evt.loaded;
      updateUploadItemDom(item, false);
    };

    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);
      if (state.canceled) { done(false); return; }

      if (xhr.status === 200) {
        var res = safeJsonParse(xhr.responseText) || {};
        var nextOffset = typeof res.receivedBytes === 'number' ? res.receivedBytes : end;
        item.loaded = nextOffset;
        updateUploadItemDom(item, true);
        uploadChunkWithResume(item, nextOffset, chunkSize, 0, done);
        return;
      }

      if (xhr.status === 409 && retries < 3) {
        var conflict = safeJsonParse(xhr.responseText);
        if (conflict && typeof conflict.receivedBytes === 'number') {
          uploadChunkWithResume(item, conflict.receivedBytes, chunkSize, retries + 1, done);
          return;
        }
      }

      if (retries < 3) {
        item._needsResumeProbe = true;
        queryStatusAndResume(item, chunkSize, retries + 1, done);
        return;
      }
      done(false);
    };
    xhr.send(slice);
  }

  function queryStatusAndResume(item, chunkSize, retries, done) {
    setTimeout(function () {
      if (state.canceled) { done(false); return; }
      var sxhr = new XMLHttpRequest();
      trackXhr(sxhr);
      sxhr.open('GET', buildUrl(BASE_API + '/upload/status', {
        fileId: item.serverId,
        fileToken: item.fileToken
      }), true);
      sxhr.onreadystatechange = function () {
        if (sxhr.readyState !== 4) return;
        untrackXhr(sxhr);
        if (sxhr.status === 200) {
          var d = safeJsonParse(sxhr.responseText) || {};
          uploadChunkWithResume(item, d.receivedBytes || 0, chunkSize, retries, done);
        } else {
          done(false);
        }
      };
      sxhr.send();
    }, 600);
  }

  function finalizeChunkedFile(item, done) {
    var xhr = new XMLHttpRequest();
    trackXhr(xhr);
    xhr.open('POST', buildUrl(BASE_API + '/upload/finish', {
      fileId: item.serverId,
      fileToken: item.fileToken
    }), true);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      untrackXhr(xhr);
      done(xhr.status === 200);
    };
    xhr.send('{}');
  }

  function cancelUploads() {
    if (!state.isBusy) return;
    state.canceled = true;
    var xhrs = state.activeXhrs.slice();
    state.activeXhrs = [];
    for (var i = 0; i < xhrs.length; i++) {
      try { xhrs[i].abort(); } catch (e) {}
    }
    for (var j = 0; j < state.uploadQueue.length; j++) {
      if (state.uploadQueue[j].status === 'sending') {
        state.uploadQueue[j].status = 'failed';
      }
    }
    var metas = state.activeFileMetas;
    state.activeFileMetas = {};
    for (var key in metas) {
      if (Object.prototype.hasOwnProperty.call(metas, key)) {
        var ax = new XMLHttpRequest();
        ax.open('POST', buildUrl(BASE_API + '/upload/abort', metas[key]), true);
        ax.send();
      }
    }
    finishUploadBatch('warn', tr('uploadCanceled'));
  }

  function finishUploadBatch(bannerType, message) {
    state.isBusy = false;
    state.activeXhrs = [];
    state.activeFileMetas = {};
    renderUploadList();
    showBanner(bannerType, message);
  }

  function extractClipboardFiles(clipboardData) {
    var result = [];
    if (!clipboardData) return result;
    if (clipboardData.files && clipboardData.files.length > 0) {
      for (var i = 0; i < clipboardData.files.length; i++) {
        result.push(clipboardData.files[i]);
      }
      return result;
    }
    if (clipboardData.items && clipboardData.items.length > 0) {
      for (var j = 0; j < clipboardData.items.length; j++) {
        var it = clipboardData.items[j];
        if (it.kind === 'file' && typeof it.getAsFile === 'function') {
          var f = it.getAsFile();
          if (f) result.push(f);
        }
      }
    }
    return result;
  }

  document.addEventListener('paste', function (e) {
    if (state.isBusy || state.locked || !state.info) return;
    var active = document.activeElement;
    var isInput = active && (active.tagName === 'INPUT' || active.tagName === 'TEXTAREA');
    var pastedFiles = extractClipboardFiles(e.clipboardData);
    if (pastedFiles.length > 0) {
      e.preventDefault();
      addUploadFiles(pastedFiles);
      setMobileTab('upload');
      return;
    }
    if (isInput) return;
  });

  // Bind UI events
  el.langBtn.addEventListener('click', function () {
    state.lang = state.lang === 'zh' ? 'en' : 'zh';
    state.manualLang = true;
    safeStorageSet('pd_ws_lang', state.lang);
    safeStorageSet('pd_ws_lang_manual', '1');
    applyThemeAndLang();
  });

  el.themeBtn.addEventListener('click', function () {
    state.theme = state.theme === 'dark' ? 'light' : 'dark';
    safeStorageSet('pd_ws_theme', state.theme);
    safeStorageSet('pd_theme', state.theme);
    applyThemeAndLang();
  });

  if (el.tabUploadBtn) el.tabUploadBtn.addEventListener('click', function () { setMobileTab('upload'); });
  if (el.tabSharedBtn) el.tabSharedBtn.addEventListener('click', function () { setMobileTab('shared'); });
  if (el.tabClipboardBtn) el.tabClipboardBtn.addEventListener('click', function () { setMobileTab('clipboard'); });
  if (el.reconnectBtn) el.reconnectBtn.addEventListener('click', connectSse);

  el.pinSubmitBtn.addEventListener('click', function () {
    state.pin = el.pinInput.value.trim();
    fetchInfo();
  });

  el.pinInput.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' || e.keyCode === 13) {
      state.pin = el.pinInput.value.trim();
      fetchInfo();
    }
  });

  el.pickMediaBtn.addEventListener('click', function (e) {
    e.stopPropagation();
    if (!state.isBusy) el.mediaInput.click();
  });

  el.pickFilesBtn.addEventListener('click', function (e) {
    e.stopPropagation();
    if (!state.isBusy) el.fileInput.click();
  });

  el.mediaInput.addEventListener('change', function () {
    addUploadFiles(el.mediaInput.files);
    el.mediaInput.value = '';
  });

  el.fileInput.addEventListener('change', function () {
    addUploadFiles(el.fileInput.files);
    el.fileInput.value = '';
  });

  ['dragenter', 'dragover'].forEach(function (evtName) {
    el.dropzone.addEventListener(evtName, function (e) {
      e.preventDefault();
      e.stopPropagation();
      if (!state.isBusy) el.dropzone.classList.add('dragover');
    });
  });

  ['dragleave', 'drop'].forEach(function (evtName) {
    el.dropzone.addEventListener(evtName, function (e) {
      e.preventDefault();
      e.stopPropagation();
      el.dropzone.classList.remove('dragover');
    });
  });

  el.dropzone.addEventListener('drop', function (e) {
    if (!state.isBusy && e.dataTransfer && e.dataTransfer.files) {
      addUploadFiles(e.dataTransfer.files);
    }
  });

  el.clearQueueBtn.addEventListener('click', function () {
    if (!state.isBusy) {
      state.uploadQueue = [];
      renderUploadList();
    }
  });

  el.startUploadBtn.addEventListener('click', function () {
    startUploads(false);
  });
  if (el.retryFailedBtn) {
    el.retryFailedBtn.addEventListener('click', function () {
      startUploads(true);
    });
  }
  el.cancelUploadBtn.addEventListener('click', cancelUploads);
  el.clipSendBtn.addEventListener('click', sendClipboard);

  applyThemeAndLang();
  if (!token) {
    lockWorkspace(tr('invalid'));
  } else {
    fetchInfo();
  }
})();
