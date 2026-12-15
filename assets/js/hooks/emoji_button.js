import { EmojiButton as emojiButton } from '@joeattardi/emoji-button';

const EmojiButton = {
  mounted() {
    // Picker lives in body; stop its clicks reaching LiveView's phx-click-away.
    this.pickerRoot = document.body.appendChild(document.createElement("div"));
    this.pickerRoot.onclick = e => e.stopPropagation();

    const picker = this.picker = new emojiButton({zIndex: 100, rootElement: this.pickerRoot});
    const inputEl = document.querySelector(`#${this.el.dataset.inputId}`);
    if (!inputEl) {
      console.warn("Input element for EmojiButton ", this.el.id, " not found. Emoji button disabled.")
      return;
    }

    picker.on("emoji", selection => {
      inputEl.value += selection.emoji;
    });

    picker.on("hidden", () => {
      const end = inputEl.value.length;
      inputEl.setSelectionRange(end, end);
      inputEl.focus();
    });
    this.el.addEventListener("click", () => picker.togglePicker(this.el));
  },

  destroyed() {
    if (this.picker.isPickerVisible()) this.picker.hidePicker();
    this.picker.destroyPicker();
    this.pickerRoot.remove();
  }

};

export default EmojiButton;
