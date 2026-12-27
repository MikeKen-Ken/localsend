(function () {
  var BASE_URL = '/api/localsend/v2';

  var i18n = {};
  var sessionId = sessionStorage.getItem('sessionId');
  var queryParams = location.search.slice(1).split('&');
  var queryPin = null;
  var queryToken = null;
  var isZh = ((navigator.language || '').toLowerCase().indexOf('zh') === 0);
  var pinBusy = false;
  var currentPreviewText = null;

  for (var i = 0; i < queryParams.length; i++) {
    var pair = queryParams[i].split('=');
    if (pair[0] === 'pin' && pair.length > 1) {
      queryPin = decodeURIComponent(pair.slice(1).join('='));
    } else if (pair[0] === 'token' && pair.length > 1) {
      queryToken = decodeURIComponent(pair.slice(1).join('='));
    }
  }

  var el = {
    themeBtn: document.getElementById('theme-btn'),
    senderInfo: document.getElementById('sender-info'),
    avatarWrap: document.getElementById('sender-avatar-wrap'),
    senderName: document.getElementById('sender-name'),
    usesStatus: document.getElementById('uses-status'),
    statusText: document.getElementById('status-text'),
    pinCard: document.getElementById('pin-card'),
    pinForm: document.getElementById('pin-form'),
    pinLabel: document.getElementById('pin-label'),
    pinInput: document.getElementById('pin-input'),
    pinSubmitBtn: document.getElementById('pin-submit-btn'),
    pinError: document.getElementById('pin-error'),
    zipWrap: document.getElementById('zip-wrap'),
    zipDownloadBtn: document.getElementById('zip-download-btn'),
    textPreviewCard: document.getElementById('text-preview-card'),
    textPreviewTitle: document.getElementById('text-preview-title'),
    textPreviewBody: document.getElementById('text-preview-body'),
    copyPreviewBtn: document.getElementById('copy-preview-btn'),
    fileList: document.getElementById('file-list'),
    singleFile: document.getElementById('single-file')
  };

  function trFallback(key, enFallback, zhFallback) {
    if (i18n && i18n[key]) return i18n[key];
    return isZh ? zhFallback : enFallback;
  }

  function initTheme() {
    var stored = null;
    try {
      stored = localStorage.getItem('pd_theme') || localStorage.getItem('pd_ws_theme');
    } catch (e) {}
    var prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
    var currentTheme = stored || (prefersDark ? 'dark' : 'light');
    if (stored) {
      document.documentElement.setAttribute('data-theme', stored);
    }
    if (el.themeBtn) {
      el.themeBtn.addEventListener('click', function () {
        currentTheme = currentTheme === 'dark' ? 'light' : 'dark';
        document.documentElement.setAttribute('data-theme', currentTheme);
        try {
          localStorage.setItem('pd_theme', currentTheme);
          localStorage.setItem('pd_ws_theme', currentTheme);
        } catch (e) {}
      });
    }
  }

  function appendQueryParam(url, key, value) {
    return url + (url.indexOf('?') >= 0 ? '&' : '?') + key + '=' + encodeURIComponent(value);
  }

  function showPinCard(showError) {
    el.pinLabel.textContent = trFallback('enterPin', 'Enter PIN', '输入 PIN');
    el.pinSubmitBtn.textContent = trFallback('pinSubmit', 'Unlock', '解锁');
    el.pinCard.classList.remove('is-hidden');
    if (showError) {
      el.pinError.textContent = trFallback('invalidPin', 'Invalid PIN', 'PIN 无效');
      el.pinError.classList.remove('is-hidden');
    } else {
      el.pinError.textContent = '';
      el.pinError.classList.add('is-hidden');
    }
    el.pinInput.disabled = false;
    el.pinSubmitBtn.disabled = false;
    el.pinInput.focus();
  }

  function hidePinCard() {
    el.pinCard.classList.add('is-hidden');
    el.pinError.classList.add('is-hidden');
    el.pinError.textContent = '';
  }

  function firstRequestFiles() {
    el.statusText.textContent = trFallback('waiting', 'Waiting for response…', '正在请求文件…');
    var initialUrl = BASE_URL + '/prepare-download';

    if (sessionId) {
      initialUrl = appendQueryParam(initialUrl, 'sessionId', sessionId);
    }
    if (queryPin) {
      initialUrl = appendQueryParam(initialUrl, 'pin', queryPin);
    }
    if (queryToken) {
      initialUrl = appendQueryParam(initialUrl, 'token', queryToken);
    }

    makeRequest(initialUrl, 'POST', function (response) {
      if (response.status === 401) {
        showPinCard(Boolean(queryPin));
        return;
      }

      if (response.status === 403) {
        hidePinCard();
        el.statusText.textContent = trFallback('rejected', 'Rejected', '已拒绝');
        return;
      }

      if (response.status === 429) {
        hidePinCard();
        el.statusText.textContent = trFallback('tooManyAttempts', 'Too many attempts', '尝试次数过多');
        return;
      }

      if (response.status !== 200) {
        el.statusText.textContent = 'Error: ' + response.status;
        return;
      }

      hidePinCard();
      handleSuccess(response);
    });
  }

  function submitPinForm(evt) {
    if (evt && evt.preventDefault) evt.preventDefault();
    if (pinBusy) return;

    var pin = el.pinInput.value ? el.pinInput.value.trim() : '';
    if (!pin) {
      showPinCard(true);
      return;
    }

    pinBusy = true;
    el.pinInput.disabled = true;
    el.pinSubmitBtn.disabled = true;
    el.pinError.classList.add('is-hidden');

    var pinUrl = appendQueryParam(BASE_URL + '/prepare-download', 'pin', pin);
    if (queryToken) {
      pinUrl = appendQueryParam(pinUrl, 'token', queryToken);
    }

    makeRequest(pinUrl, 'POST', function (response) {
      pinBusy = false;
      if (response.status === 401) {
        showPinCard(true);
        el.pinInput.select();
        return;
      }

      if (response.status === 403) {
        hidePinCard();
        el.statusText.textContent = trFallback('rejected', 'Rejected', '已拒绝');
        return;
      }

      if (response.status === 429) {
        hidePinCard();
        el.statusText.textContent = trFallback('tooManyAttempts', 'Too many attempts', '尝试次数过多');
        return;
      }

      if (response.status !== 200) {
        el.pinInput.disabled = false;
        el.pinSubmitBtn.disabled = false;
        el.pinError.textContent = 'Error: ' + response.status;
        el.pinError.classList.remove('is-hidden');
        return;
      }

      hidePinCard();
      handleSuccess(response);
    });
  }

  function makeRequest(url, method, callback) {
    var xhr = new XMLHttpRequest();
    xhr.open(method, url, true);
    xhr.onreadystatechange = function () {
      if (xhr.readyState === 4) {
        callback(xhr);
      }
    };
    xhr.send();
  }

  function fetchI18n(then) {
    var i18nUrl = queryToken ? appendQueryParam('/i18n.json', 'token', queryToken) : '/i18n.json';
    makeRequest(i18nUrl, 'GET', function (response) {
      if (response.status === 200) {
        i18n = JSON.parse(response.responseText);
        renderSenderInfo(i18n);
        then();
        return;
      }
      el.statusText.textContent = response.status === 403
        ? trFallback('error403Hint', 'Share link expired or unauthorized.', '该分享链接已失效或未授权。')
        : ('Error: ' + response.status);
    });
  }

  function renderSenderInfo(data) {
    if (!data.senderAlias) {
      return;
    }

    el.senderName.textContent = data.senderAlias;
    if (data.usesStatus) {
      el.usesStatus.textContent = data.usesStatus;
      el.usesStatus.classList.remove('is-hidden');
    } else {
      el.usesStatus.classList.add('is-hidden');
    }

    el.avatarWrap.innerHTML = '';
    if (data.avatarUrl) {
      var img = document.createElement('img');
      img.id = 'sender-avatar';
      img.alt = data.senderAlias;
      img.src = data.avatarUrl;
      img.addEventListener('error', function () {
        el.avatarWrap.innerHTML = '';
        renderAvatarPlaceholder(el.avatarWrap, data.senderAlias);
      });
      el.avatarWrap.appendChild(img);
    } else {
      renderAvatarPlaceholder(el.avatarWrap, data.senderAlias);
    }

    el.senderInfo.classList.remove('is-hidden');
  }

  function renderAvatarPlaceholder(container, alias) {
    var placeholder = document.createElement('div');
    placeholder.id = 'sender-avatar-placeholder';
    placeholder.textContent = alias && alias.length > 0 ? alias.charAt(0).toUpperCase() : '?';
    container.appendChild(placeholder);
  }

  function loadDownloadedSet(sid) {
    try {
      var raw = sessionStorage.getItem('pd_dl_' + sid);
      return raw ? JSON.parse(raw) : {};
    } catch (e) {
      return {};
    }
  }

  function markDownloaded(sid, fileId) {
    try {
      var map = loadDownloadedSet(sid);
      map[fileId] = true;
      sessionStorage.setItem('pd_dl_' + sid, JSON.stringify(map));
    } catch (e) {}
  }

  function copyTextCompat(text, onDone) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(onDone).catch(function () {
        fallbackCopy(text, onDone);
      });
      return;
    }
    fallbackCopy(text, onDone);
  }

  function fallbackCopy(text, onDone) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.top = '-9999px';
    document.body.appendChild(ta);
    ta.focus();
    ta.select();
    ta.setSelectionRange(0, ta.value.length);
    var ok = false;
    try {
      ok = document.execCommand('copy');
    } catch (e) {}
    document.body.removeChild(ta);
    if (ok && onDone) onDone();
  }

  function handleSuccess(response) {
    var data = JSON.parse(response.responseText);
    var files = data.files;
    sessionId = data.sessionId;
    sessionStorage.setItem('sessionId', sessionId);

    el.statusText.textContent = trFallback('files', 'Files', '文件') + ' (' + getKeys(data.files).length + ')';

    refreshUsesStatus();
    handleFilesDisplay(files, sessionId);
  }

  function refreshUsesStatus() {
    var i18nUrl = queryToken ? appendQueryParam('/i18n.json', 'token', queryToken) : '/i18n.json';
    makeRequest(i18nUrl, 'GET', function (response) {
      if (response.status !== 200) {
        return;
      }
      var data = JSON.parse(response.responseText);
      if (data.usesStatus) {
        el.usesStatus.textContent = data.usesStatus;
      }
    });
  }

  function buildFileCard(fileId, file, index, sid, downloadedMap) {
    var a = document.createElement('a');
    a.className = 'file-item' + (downloadedMap[fileId] ? ' is-downloaded' : '');
    a.href = BASE_URL + '/download?sessionId=' + encodeURIComponent(sid) + '&fileId=' + encodeURIComponent(fileId);

    var left = document.createElement('div');
    left.className = 'file-left';

    var indexCell = document.createElement('div');
    indexCell.className = 'file-index-cell';
    indexCell.textContent = String(index + 1);

    var nameCell = document.createElement('div');
    nameCell.className = 'file-name-cell';
    nameCell.textContent = file.fileName;

    left.appendChild(indexCell);
    left.appendChild(nameCell);

    var right = document.createElement('div');
    right.className = 'file-right';

    var sizeCell = document.createElement('div');
    sizeCell.className = 'file-size-cell';
    sizeCell.textContent = formatBytes(file.size);

    var badge = document.createElement('span');
    badge.className = 'downloaded-badge';
    badge.textContent = trFallback('downloadedBadge', 'Downloaded', '已下载');

    right.appendChild(sizeCell);
    right.appendChild(badge);

    a.appendChild(left);
    a.appendChild(right);

    a.addEventListener('click', function () {
      a.classList.add('is-downloaded');
      markDownloaded(sid, fileId);
    });

    return a;
  }

  function handleFilesDisplay(files, sid) {
    var fileKeys = getKeys(files);
    var downloadedMap = loadDownloadedSet(sid);
    el.fileList.innerHTML = '';
    el.singleFile.innerHTML = '';
    el.textPreviewCard.classList.add('is-hidden');

    if (fileKeys.length === 1) {
      el.zipWrap.classList.add('is-hidden');
      var singleId = fileKeys[0];
      var single = files[singleId];
      el.singleFile.appendChild(buildFileCard(singleId, single, 0, sid, downloadedMap));

      if (single.fileType === 'text' && single.preview !== null && single.preview !== undefined) {
        currentPreviewText = String(single.preview);
        el.textPreviewTitle.textContent = trFallback('previewTitle', 'Text preview', '文本预览');
        el.textPreviewBody.textContent = currentPreviewText;
        el.copyPreviewBtn.textContent = trFallback('copy', 'Copy', '复制');
        el.textPreviewCard.classList.remove('is-hidden');
      } else {
        currentPreviewText = null;
      }
      return;
    }

    if (fileKeys.length > 1) {
      el.zipDownloadBtn.textContent = trFallback('downloadAllZip', 'Download all (ZIP)', '一键打包下载 (ZIP)');
      el.zipDownloadBtn.href = BASE_URL + '/download-zip?sessionId=' + encodeURIComponent(sid);
      el.zipWrap.classList.remove('is-hidden');
    } else {
      el.zipWrap.classList.add('is-hidden');
    }

    for (var i = 0; i < fileKeys.length; i++) {
      var fid = fileKeys[i];
      el.fileList.appendChild(buildFileCard(fid, files[fid], i, sid, downloadedMap));
    }
  }

  function formatBytes(bytes) {
    if (bytes < 1024) {
      return bytes + ' B';
    } else if (bytes < 1024 * 1024) {
      return (bytes / 1024).toFixed(1) + ' KB';
    } else if (bytes < 1024 * 1024 * 1024) {
      return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    } else {
      return (bytes / (1024 * 1024 * 1024)).toFixed(1) + ' GB';
    }
  }

  function getKeys(obj) {
    var keys = [];
    for (var key in obj) {
      if (Object.prototype.hasOwnProperty.call(obj, key)) {
        keys.push(key);
      }
    }
    return keys;
  }

  initTheme();
  if (el.pinForm) {
    el.pinForm.addEventListener('submit', submitPinForm);
  }
  if (el.copyPreviewBtn) {
    el.copyPreviewBtn.addEventListener('click', function () {
      if (currentPreviewText === null) return;
      copyTextCompat(currentPreviewText, function () {
        el.copyPreviewBtn.textContent = trFallback('copied', 'Copied to clipboard', '已复制到剪贴板');
      });
    });
  }
  fetchI18n(firstRequestFiles);
})();
