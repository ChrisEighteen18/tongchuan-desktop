'use strict';

// Isolated IndexedDB transaction double. The application runs unchanged with
// Node's actual PBKDF2/AES-GCM implementation and structured-cloned CryptoKeys.
function memoryDB() {
  const tables = new Map();
  let failNext = false;

  const db = {
    createObjectStore(name) {
      tables.set(name, new Map());
      return { createIndex() {} };
    },
    transaction(name, mode) {
      const table = tables.get(name);
      const tx = { objectStore: () => store };
      const run = action => {
        const request = {};
        queueMicrotask(() => {
          try {
            if (mode === 'readwrite' && failNext) {
              failNext = false;
              throw new DOMException('Insufficient storage', 'QuotaExceededError');
            }
            request.result = structuredClone(action());
            tx.oncomplete();
          } catch (cause) {
            tx.error = cause;
            tx.onabort();
          }
        });
        return request;
      };
      const store = {
        get: key => run(() => table.get(JSON.stringify(key))),
        add: (value, key) => run(() => {
          if (table.has(JSON.stringify(key))) throw new DOMException('Duplicate', 'ConstraintError');
          table.set(JSON.stringify(key), structuredClone(value));
          return key;
        }),
        put: (value, key) => run(() => { table.set(JSON.stringify(key), structuredClone(value)); return key; }),
        delete: key => run(() => table.delete(JSON.stringify(key))),
        index: () => ({ getAll: owner => run(() => [...table.values()].filter(row => row.owner === owner)) })
      };
      return tx;
    }
  };
  return {
    open() {
      const request = { result: db };
      queueMicrotask(() => {
        if (!tables.size) request.onupgradeneeded();
        request.onsuccess();
      });
      return request;
    },
    quota: () => { failNext = true; },
    tables
  };
}

module.exports = memoryDB;
