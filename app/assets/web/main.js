// IMPORTANT: This script works in Internet Explorer 8!

var BASE_URL = '/api/localsend/v2';

var i18n = {};
var sessionId = sessionStorage.getItem('sessionId');
var queryParams = location.search.slice(1).split('&');
var queryPin = null;
var queryToken = null;

// Parse query parameters manually for IE
for (var i = 0; i < queryParams.length; i++) {
  var pair = queryParams[i].split('=');
  if (pair[0] === 'pin') {
    queryPin = decodeURIComponent(pair[1]);
  } else if (pair[0] === 'token') {
    queryToken = decodeURIComponent(pair[1]);
  }
}

function appendQueryParam(url, key, value) {
  return url + (url.indexOf('?') >= 0 ? '&' : '?') + key + '=' + encodeURIComponent(value);
}

function firstRequestFiles() {
  document.getElementById('status-text').innerText = i18n.waiting;
  var initialUrl = BASE_URL + '/prepare-download';

  if (sessionId) {
    initialUrl = appendQueryParam(initialUrl, 'sessionId', sessionId);
    if (queryPin) {
      initialUrl = appendQueryParam(initialUrl, 'pin', queryPin);
    }
    if (queryToken) {
      initialUrl = appendQueryParam(initialUrl, 'token', queryToken);
    }
  } else {
    if (queryPin) {
      initialUrl = appendQueryParam(initialUrl, 'pin', queryPin);
    }
    if (queryToken) {
      initialUrl = appendQueryParam(initialUrl, 'token', queryToken);
    }
  }

  makeRequest(initialUrl, 'POST', function (response) {
    if (response.status === 401) {
      pinRequestFiles(true);
      return;
    }

    if (response.status === 403) {
      document.getElementById('status-text').innerText = i18n.rejected;
      return;
    }

    if (response.status === 429) {
      document.getElementById('status-text').innerText = i18n.tooManyAttempts;
      return;
    }

    if (response.status !== 200) {
      document.getElementById('status-text').innerText = 'Error: ' + response.status;
      return;
    }

    handleSuccess(response);
  });
}

function pinRequestFiles(firstAttempt) {
  var pin = prompt(i18n.enterPin + (firstAttempt ? '' : '\n' + i18n.invalidPin));
  if (!pin) {
    document.getElementById('status-text').innerText = i18n.invalidPin;
    return;
  }

  var pinUrl = appendQueryParam(BASE_URL + '/prepare-download', 'pin', pin);
  if (queryToken) {
    pinUrl = appendQueryParam(pinUrl, 'token', queryToken);
  }
  makeRequest(pinUrl, 'POST', function (response) {
    if (response.status === 401) {
      pinRequestFiles(false);
      return;
    }

    if (response.status === 403) {
      document.getElementById('status-text').innerText = i18n.rejected;
      return;
    }

    if (response.status === 429) {
      document.getElementById('status-text').innerText = i18n.tooManyAttempts;
      return;
    }

    if (response.status !== 200) {
      document.getElementById('status-text').innerText = 'Error: ' + response.status;
      return;
    }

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
    document.getElementById('status-text').innerText = response.status === 403
      ? 'Share link expired or unauthorized.'
      : ('Error: ' + response.status);
  });
}

function renderSenderInfo(data) {
  if (!data.senderAlias) {
    return;
  }

  var senderInfo = document.getElementById('sender-info');
  var avatarWrap = document.getElementById('sender-avatar-wrap');
  var senderName = document.getElementById('sender-name');
  var usesStatus = document.getElementById('uses-status');

  senderName.innerText = data.senderAlias;
  if (data.usesStatus) {
    usesStatus.innerText = data.usesStatus;
    usesStatus.style.display = 'block';
  } else {
    usesStatus.style.display = 'none';
  }

  avatarWrap.innerHTML = '';
  if (data.avatarUrl) {
    var img = document.createElement('img');
    img.id = 'sender-avatar';
    img.alt = data.senderAlias;
    img.src = data.avatarUrl;
    img.onerror = function () {
      avatarWrap.innerHTML = '';
      renderAvatarPlaceholder(avatarWrap, data.senderAlias);
    };
    avatarWrap.appendChild(img);
  } else {
    renderAvatarPlaceholder(avatarWrap, data.senderAlias);
  }

  senderInfo.style.display = 'block';
}

function renderAvatarPlaceholder(container, alias) {
  var placeholder = document.createElement('div');
  placeholder.id = 'sender-avatar-placeholder';
  placeholder.innerText = alias && alias.length > 0 ? alias.charAt(0).toUpperCase() : '?';
  container.appendChild(placeholder);
}

function init() {
  fetchI18n(firstRequestFiles);
}

function handleSuccess(response) {
  var data = JSON.parse(response.responseText);
  var files = data.files;
  sessionId = data.sessionId;
  sessionStorage.setItem('sessionId', sessionId);

  document.getElementById('status-text').innerText = i18n.files + ' (' + getKeys(data.files).length + ')';

  refreshUsesStatus();

  // Handling file display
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
      document.getElementById('uses-status').innerText = data.usesStatus;
    }
  });
}

function handleFilesDisplay(files, sessionId) {
  var html = '';
  var fileKeys = getKeys(files);
  for (var i = 0; i < fileKeys.length; i++) {
    var file = files[fileKeys[i]];
    html += '<a class="file-item" href="' + BASE_URL + '/download?sessionId=' + encodeURIComponent(sessionId) + '&fileId=' + encodeURIComponent(fileKeys[i]) + '">' +
      '<div class="file-index-cell">' + (i + 1) + '</div>' +
      '<div class="file-name-cell">' + escapeHtml(file.fileName) + '</div>' +
      '<div class="file-size-cell">' + formatBytes(file.size) + '</div>' +
      '</a>';
  }

  if (fileKeys.length === 1) {
    document.getElementById('zip-wrap').style.display = 'none';
    document.getElementById('single-file').innerHTML = html;
  } else {
    var zipWrap = document.getElementById('zip-wrap');
    var zipBtn = document.getElementById('zip-download-btn');
    if (fileKeys.length > 1 && zipWrap && zipBtn) {
      zipBtn.innerText = i18n.downloadAllZip || 'Download all (ZIP)';
      zipBtn.href = BASE_URL + '/download-zip?sessionId=' + encodeURIComponent(sessionId);
      zipWrap.style.display = 'block';
    }
    document.getElementById('file-list').innerHTML = html;
  }
}

function escapeHtml(text) {
  if (text === null || text === undefined) {
    return '';
  }
  var map = {
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#039;'
  };
  return String(text).replace(/[&<>"']/g, function (m) { return map[m]; });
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
    keys.push(key);
  }
  return keys;
}

init();
