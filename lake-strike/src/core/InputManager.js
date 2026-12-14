/**
 * Unified keyboard, mouse, and touch input manager.
 * Ignores pointer events originating on interactive UI buttons/modals.
 */
export class InputManager {
  constructor(domElement) {
    this.domElement = domElement;

    this.isActionHeld = false;
    this.actionJustPressed = false;
    this.actionJustReleased = false;

    this.keys = {
      left: false,
      right: false,
    };

    // Normalized horizontal pointer position (-1..+1) when mouse/touch moves
    this.pointerAimNormalized = null;
    this.lureSwitchRequested = null;

    this._onAnyInteractionCallbacks = [];
    this._bindEvents();
  }

  onFirstInteraction(cb) {
    this._onAnyInteractionCallbacks.push(cb);
  }

  _fireInteraction() {
    if (this._onAnyInteractionCallbacks.length === 0) return;
    const cbs = this._onAnyInteractionCallbacks.splice(0);
    for (const cb of cbs) cb();
  }

  _isUIEvent(target) {
    if (!target || !(target instanceof Element)) return false;
    return Boolean(
      target.closest(
        'button, .title-card, .catch-card, .trophy-dialog, .lure-selector, .top-actions'
      )
    );
  }

  _bindEvents() {
    window.addEventListener('keydown', (e) => {
      if (e.code === 'ArrowLeft' || e.code === 'KeyA') {
        this.keys.left = true;
        this.pointerAimNormalized = null;
      } else if (e.code === 'ArrowRight' || e.code === 'KeyD') {
        this.keys.right = true;
        this.pointerAimNormalized = null;
      } else if (e.code === 'Space') {
        e.preventDefault();
        this._fireInteraction();
        if (!this.isActionHeld) {
          this.isActionHeld = true;
          this.actionJustPressed = true;
        }
      } else if (e.code === 'Digit1') {
        this.lureSwitchRequested = 'popper';
      } else if (e.code === 'Digit2') {
        this.lureSwitchRequested = 'crankbait';
      }
    });

    window.addEventListener('keyup', (e) => {
      if (e.code === 'ArrowLeft' || e.code === 'KeyA') {
        this.keys.left = false;
      } else if (e.code === 'ArrowRight' || e.code === 'KeyD') {
        this.keys.right = false;
      } else if (e.code === 'Space') {
        e.preventDefault();
        if (this.isActionHeld) {
          this.isActionHeld = false;
          this.actionJustReleased = true;
        }
      }
    });

    // Pointer events (unifies mouse + touch)
    window.addEventListener('pointerdown', (e) => {
      if (e.button !== 0 && e.pointerType === 'mouse') return;
      if (this._isUIEvent(e.target)) return;
      this._fireInteraction();
      this._updatePointerAim(e.clientX);
      if (!this.isActionHeld) {
        this.isActionHeld = true;
        this.actionJustPressed = true;
      }
    });

    window.addEventListener('pointermove', (e) => {
      if (this._isUIEvent(e.target)) return;
      if (e.pointerType === 'mouse' || e.buttons > 0) {
        this._updatePointerAim(e.clientX);
      }
    });

    const releasePointer = () => {
      if (this.isActionHeld) {
        this.isActionHeld = false;
        this.actionJustReleased = true;
      }
    };

    window.addEventListener('pointerup', releasePointer);
    window.addEventListener('pointercancel', releasePointer);
    window.addEventListener('blur', () => {
      this.keys.left = false;
      this.keys.right = false;
      releasePointer();
    });
  }

  _updatePointerAim(clientX) {
    const w = window.innerWidth || 1;
    const norm = (clientX / w) * 2 - 1;
    this.pointerAimNormalized = Math.max(-1, Math.min(1, norm));
  }

  getKeyboardAimAxis() {
    return (this.keys.right ? 1 : 0) - (this.keys.left ? 1 : 0);
  }

  consumeLureSwitch() {
    const req = this.lureSwitchRequested;
    this.lureSwitchRequested = null;
    return req;
  }

  /**
   * Call once at the end of each frame to clear one-shot edge flags.
   */
  endFrame() {
    this.actionJustPressed = false;
    this.actionJustReleased = false;
  }
}
