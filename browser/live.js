/** Decode the projection from server-rendered HTML without evaluating model data as markup. */
function initialState(encoded) {
  const text = atob(encoded.replaceAll('-', '+').replaceAll('_', '/'));
  return JSON.parse(new TextDecoder().decode(Uint8Array.from(text, c => c.charCodeAt(0))));
}

function revision(value) {
  return typeof value === 'string' && /^(0|[1-9][0-9]{0,18})$/.test(value) ? BigInt(value) : -1n;
}

function scalar(value) {
  return typeof value === 'boolean' || typeof value === 'string' || Number.isFinite(value);
}

/** Match the generated projection even when the initial page is empty. */
function listValidator(name, columns) {
  const fields = ['turlo_key', ...columns];
  const types = new Map();
  return data => {
    if (!data || Object.keys(data).length !== 1 || !Object.hasOwn(data, name)) return false;
    const rows = data[name];
    if (!Array.isArray(rows) || rows.length > 100) return false;
    const keys = new Set();
    const observed = new Map(types);
    for (const row of rows) {
      if (!row || typeof row !== 'object' || Object.keys(row).length !== fields.length ||
          typeof row.turlo_key !== 'string' || !row.turlo_key || keys.has(row.turlo_key)) return false;
      keys.add(row.turlo_key);
      for (const field of fields) {
        const value = row[field];
        if (!Object.hasOwn(row, field) || !scalar(value) ||
            (observed.has(field) && observed.get(field) !== typeof value)) return false;
        if (field.startsWith('turlo_url_') && (typeof value !== 'string' ||
            !/^\/_turlo\/events\/[a-zA-Z0-9_.=-]+$/.test(value))) return false;
        observed.set(field, typeof value);
      }
    }
    for (const [key,type] of observed) types.set(key,type);
    return true;
  };
}

/** Receive absolute, monotonically versioned snapshots. The server owns the field set. */
export function syncTarget(url, initial, list, columns, query, initialQuery = false) {
  const validate = list && listValidator(list, columns);
  const fields = Object.keys(initial.data);
  let cursor = revision(initial.revision);
  if (cursor < 0n || !/^\/_turlo\/live\/[a-zA-Z0-9_.=-]+$/.test(url) ||
      !fields.length || !fields.every(k => /^[a-z][a-z0-9_]*$/.test(k) &&
        k !== 'constructor' && k !== 'prototype'  ) ||
      !(validate ? validate(initial.data) : fields.every(k => scalar(initial.data[k])))) {
    throw new Error('Invalid Turlo live view');
  }
  if (query !== undefined) {
    // A different query can have a different page at the same database revision.
    if (!initialQuery) cursor = -1n;
    if (query) url += '?q=' + encodeURIComponent(query);
  }
  return {
    receive(apply) {
      let active = true;
      const source = new EventSource(url);
      source.onmessage = event => {
        if (!active) return;
        let frame;
        try { frame = JSON.parse(event.data); } catch { return; }
        const next = revision(frame?.revision);
        if (next <= cursor || event.lastEventId !== frame.revision) return;
        const data = frame.data;
        if (validate ? !validate(data) : !data || typeof data !== 'object' || Array.isArray(data) ||
            Object.keys(data).length !== fields.length ||
            !fields.every(k => Object.hasOwn(data, k) && scalar(data[k]) &&
              typeof data[k] === typeof initial.data[k])) return;
        apply(data, {mode: 'merge'});
        cursor = next;
      };
      return () => {
        active = false;
        source.onmessage = null;
        source.close();
      };
    }
  };
}

/** Share one event cursor and connection among the channel's mounted scopes. */
export function channelTarget(url, floor, fields, deliver) {
  let cursor = revision(floor);
  if (cursor < 0n || !/^\/_turlo\/channel\/[a-zA-Z0-9_.=-]+\/[a-zA-Z0-9_.=-]+$/.test(url) ||
      !fields.length || !fields.every(f => /^[a-z][a-z0-9_]*$/.test(f) &&
        !['constructor','prototype','turlo'].includes(f))) throw new Error('Invalid Turlo channel');
  let source;
  let count = 0;
  function close() {
    if (!source) return;
    source.onmessage = null;
    source.close();
    source = undefined;
  }
  function start() {
    if (!count || source) return;
    source = new EventSource(url + '?since=' + cursor);
    source.onmessage = event => {
      let frame;
      try { frame = JSON.parse(event.data); } catch { return; }
      const next = revision(frame?.revision);
      if (next <= cursor || event.lastEventId !== frame.revision) return;
      if (frame.reset === true) { cursor = next; return; }
      const data = frame.data;
      if (next !== cursor + 1n || !data || typeof data !== 'object' ||
          Object.keys(data).length !== fields.length ||
          !fields.every(k => Object.hasOwn(data,k) && typeof data[k] === 'string')) return;
      cursor = next;
      deliver(data);
    };
  }
  return () => {
    if (++count === 1) {
      window.addEventListener('pagehide', close);
      window.addEventListener('pageshow', start);
      start();
    }
    let active = true;
    return () => {
      if (!active) return;
      active = false;
      if (--count) return;
      close();
      window.removeEventListener('pagehide', close);
      window.removeEventListener('pageshow', start);
    };
  };
}

/** Install the generated view's AngularTS model before ng-app is bootstrapped. */
export function startLive(angular, doc) {
  const page = doc.querySelector('[ng-app="turloLive"]');
  if (!page) return false;
  const roots = page.hasAttribute('data-turlo-live') ? [page] : page.querySelectorAll('[data-turlo-live]');
  if (!roots.length) return false;
  const app = angular.module('turloLive', []);
  roots.forEach((root, index) => installView(app, root, index));
  angular.init(doc);
  return true;
}

/** Give each server-rendered occurrence its own AngularTS model and lifecycle. */
function installView(app, root, index) {
  const name = 'TurloLive' + index;
  const modelName = 'turloRecord' + index;
  root.setAttribute('ng-controller', name + ' as turlo');
  const initial = initialState(root.dataset.turloInitial);
  const {turloLive, turloList, turloFields} = root.dataset;
  const model = root.dataset.turloFilter;
  const targetFor = query => syncTarget(turloLive, initial, turloList, turloFields?.split(','), query);
  const initialQuery = model ? root.dataset.turloQuery ?? "" : "";
  const initialTarget = syncTarget(turloLive, initial, turloList, turloFields?.split(','), initialQuery || undefined, true);
  if (turloList) {
    const repeat = root.querySelector('template[data-turlo-repeat]');
    for (const verb of ['get', 'post']) {
      const attr = 'data-turlo-' + verb;
      for (const button of repeat.content.querySelectorAll('[' + attr + ']')) {
        button.setAttribute('ng-' + verb, '{{' + button.getAttribute(attr) + '}}');
        button.removeAttribute(attr);
      }
    }
    for (const row of root.querySelectorAll('[data-turlo-row]')) row.remove();
    repeat.replaceWith(repeat.content);
  }
  if (root.dataset.turloChannel) {
    const {turloChannel, turloFloor, turloColumns, turloTopic} = root.dataset;
    let subscribe;
    app.controller('TurloChannel', ['$eventBus', function Channel(bus) {
      subscribe ??= channelTarget(turloChannel, turloFloor, turloColumns.split(','),
        data => bus.publish(turloTopic, data));
      this.$onDestroy = subscribe();
    }]);
  }
  app.model(modelName, () => initial.data);
  app.controller(name, [modelName, '$scope', function LiveController(record, scope) {
    this.record = record;
    let target = initialTarget;
    let stop, timer, unwatch;
    let visible = true;
    const start = () => {
      visible = true;
      if (target) stop ??= record.$sync(target);
    };
    const close = () => {
      visible = false;
      clearTimeout(timer);
      stop?.();
      stop = undefined;
    };
    if (model) {
      let query = initialQuery;
      scope[model] = query;
      unwatch = scope.$watch(model, value => {
        const next = value ?? '';
        if (next === query) return;
        query = next;
        clearTimeout(timer);
        stop?.();
        stop = undefined;
        target = undefined;
        record[turloList] = [];
        if (typeof next !== 'string' || /[\x00-\x1f\x7f]/.test(next) ||
            new TextEncoder().encode(next).length > 256) return;
        target = targetFor(next);
        if (visible) timer = setTimeout(start, 150);
      });
    }
    const observer = new MutationObserver(() => {
      if (!root.isConnected) this.$onDestroy();
    });
    observer.observe(root.ownerDocument, {childList: true, subtree: true});
    this.$onDestroy = () => {
      observer.disconnect();
      unwatch?.();
      close();
      window.removeEventListener('pagehide', close);
      window.removeEventListener('pageshow', start);
    };
    window.addEventListener('pagehide', close);
    window.addEventListener('pageshow', start);
    start();
  }]);
}
