// Deno removes (or stubs out) Object.prototype.__proto__; @pdf-lib/fontkit sets
// up its classes with it (`Sub.__proto__ = Super`) while it loads. Puts the
// standard accessor back when it doesn't work. Must be imported BEFORE fontkit
// (see pdf.ts).
const parent = {};
const probe = {} as { __proto__: unknown };
probe.__proto__ = parent;
if (Object.getPrototypeOf(probe) !== parent) {
  Object.defineProperty(Object.prototype, '__proto__', {
    configurable: true,
    enumerable: false,
    get(this: unknown) {
      return Object.getPrototypeOf(this);
    },
    set(this: unknown, proto: unknown) {
      if (this === null || (typeof this !== 'object' && typeof this !== 'function')) return;
      if (proto === null || typeof proto === 'object' || typeof proto === 'function') Object.setPrototypeOf(this, proto as object | null);
    },
  });
}
