// Focuses a slideover's first field once its panel has finished sliding in.
// daisyUI keeps .drawer-side `visibility: hidden` during its own transition, so a
// JS.focus_first in the same command as the show can't reach the fields yet.
// LiveView dispatches `phx:show-end` on the panel when the show transition ends;
// it doesn't bubble, so we listen in the capture phase on the slideover root.
const FOCUSABLE = [
  "input:not([type=hidden]):not([disabled])",
  "select:not([disabled])",
  "textarea:not([disabled])",
  "button:not([disabled])",
  "a[href]",
  "[tabindex]:not([tabindex='-1'])",
].join(", ");

const SlideoverFocus = {
  mounted() {
    this.onShowEnd = (event) => {
      if (event.target.id !== `${this.el.id}-container`) return;
      // Phoenix.FocusWrap focuses the container on the same event, after this capture
      // listener runs, so wait a tick to move focus to the field.
      setTimeout(() => {
        const body = this.el.querySelector(`#${this.el.id}-body`);
        const field = body && body.querySelector(FOCUSABLE);
        if (field) field.focus();
      }, 0);
    };
    this.el.addEventListener("phx:show-end", this.onShowEnd, true);
  },
  destroyed() {
    this.el.removeEventListener("phx:show-end", this.onShowEnd, true);
  },
};

export default SlideoverFocus;
