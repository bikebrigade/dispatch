import L from "leaflet"

// Delivery sign-up page: the week as one scrolling list of days, with a day strip and a
// map kept in view.
//
// - The map shows the pins for the day being read. Scrolling the list moves to the next
//   day once its heading reaches the top; tapping a day in the strip jumps there. Pins
//   fade out and back in when the day changes.
// - Each pickup spot is one pin with the program's short code. A spot with several
//   programs collapses to one code plus "+N"; tapping "+N" opens a code per program.
// - One delivery can be selected at a time, from its card or its pin. Its card swaps its
//   status chip for its action button (CSS keyed on data-selected) and its pin stays open.
//   Tapping empty map clears the selection; so does scrolling or jumping to another day.
// - A delivery that hides its address has no pin. Its neighbourhood is shaded instead, with
//   its code in a dashed pill inside (data-area on the card, shapes in data-areas here).
//
// - Wide screens (1280px+): the list scrolls in its own column with the map filling the
//   other, and pointing at a card highlights its pin. From tablet width up, cards always
//   show their button (CSS only).
//
// The server renders every card with the data the map needs (data-code, data-lat, ...);
// this hook only reads it, so LiveView updates (another rider signing up) just redraw.

const FADE_MS = 150
const TORONTO = [43.6532, -79.3832]

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]))

const PILL = "inline-flex items-center rounded-full border font-bold tracking-wide whitespace-nowrap shadow-md cursor-pointer"
const PILL_IDLE = "h-6 px-2.5 text-xs border-base-content/15 bg-base-100 text-primary"
const PILL_ON = "h-7 px-3 text-[13px] border-primary bg-primary text-primary-content"
// The pin of the card under the pointer: outlined and a little bigger.
const PILL_WARM = "h-7 px-3 text-[13px] border-2 border-primary bg-base-100 text-primary"
// A delivery somewhere in a shaded neighbourhood, not at a spot.
const PILL_AREA = "h-6 px-2.5 text-xs border-dashed border-primary bg-base-100 text-primary"

const SignupWeek = {
  mounted() {
    this.selected = null // dom id of the selected card
    this.expanded = null // spot key opened with "+N"
    this.lastPicked = {} // spot key -> dom id of the program last picked there
    this.day = null
    this.lockUntil = 0

    this.hovered = null // dom id of the card under the pointer (wide screens)
    this.panel = this.el.querySelector("[data-sticky-panel]")
    this.list = this.el.querySelector("[data-list]")
    this.deskStrip = this.el.querySelector("[data-desk-strip]")
    this.dayLabel = this.el.querySelector("[data-map-day]")
    // Wide screens: the list scrolls in its own column beside a full-height map. Phones: the page scrolls.
    this.wide = window.matchMedia("(min-width: 1280px)")

    this.map = L.map(this.el.querySelector("[data-map]"), { zoomControl: false, scrollWheelZoom: false }).setView(TORONTO, 12)
    L.control.zoom({ position: "bottomright" }).addTo(this.map)
    // Drop Leaflet's own credit so the required map credits fit on one line on phones.
    this.map.attributionControl.setPrefix(false)
    L.tileLayer("https://api.mapbox.com/styles/v1/{id}/tiles/{z}/{x}/{y}?access_token={accessToken}", {
      attribution: '© <a href="https://www.mapbox.com/about/maps/">Mapbox</a> © <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
      maxZoom: 18,
      id: "mapbox/light-v10",
      tileSize: 512,
      zoomOffset: -1,
      accessToken: this.el.dataset.mapboxToken,
    }).addTo(this.map)
    this.shapes = L.layerGroup().addTo(this.map)
    this.pins = L.layerGroup().addTo(this.map)
    this.readAreas()
    this.map.on("click", () => this.clear())

    this.onClick = (e) => this.handleClick(e)
    this.onScroll = () => {
      if (this.scrollQueued) return
      this.scrollQueued = true
      requestAnimationFrame(() => { this.scrollQueued = false; this.spy() })
    }
    this.onResize = () => { this.measure(); this.map.invalidateSize() }
    // Pointing at a card highlights its pin (wide screens; the cards themselves don't change).
    this.onPointer = (e) => {
      if (!this.wide.matches) return
      const card = e.type === "mouseout" ? null : e.target.closest("[data-signup-item]")
      if (e.type === "mouseout" && e.relatedTarget?.closest?.("[data-signup-item]")?.id === this.hovered) return
      const id = card && card.dataset.day === this.day ? card.id : null
      if (id !== this.hovered) { this.hovered = id; this.drawPins() }
    }
    this.el.addEventListener("click", this.onClick)
    this.list.addEventListener("mouseover", this.onPointer)
    this.list.addEventListener("mouseout", this.onPointer)
    window.addEventListener("scroll", this.onScroll, { passive: true })
    this.list.addEventListener("scroll", this.onScroll, { passive: true })
    window.addEventListener("resize", this.onResize)

    this.measure()
    this.map.invalidateSize()
    this.openWeek()
  },

  // Start on the week's opening day (today if it's in this week, otherwise Monday), with
  // nothing selected. Runs on mount and whenever the week changes (the week links patch
  // the page, so the hook stays mounted).
  openWeek() {
    this.week = this.el.dataset.week
    this.selected = null
    this.expanded = null
    this.hovered = null
    this.day = null
    this.spied = null
    const first = this.el.querySelector("[data-day-section]")
    const initial = this.el.dataset.initialDay
    this.setDay(initial, { instant: true })
    if (first && first.id !== initial) {
      requestAnimationFrame(() => this.jumpTo(initial, false))
    } else {
      this.list.scrollTo({ top: 0 })
      if (!this.wide.matches) window.scrollTo({ top: 0 })
    }
  },

  updated() {
    // The patch drops the CSS variables measure() set on this element, so set them again.
    this.measure()
    this.readAreas()
    if (this.el.dataset.week !== this.week) return this.openWeek()
    if (this.selected && !document.getElementById(this.selected)) this.selected = null
    this.applySelection()
    this.markDay()
    this.drawPins()
    // Re-frame only if the day's pickup spots changed (e.g. a campaign was added), not on every count update.
    if (this.spotsSignature() !== this.fittedSignature) this.fit()
  },

  destroyed() {
    window.removeEventListener("scroll", this.onScroll)
    this.list.removeEventListener("scroll", this.onScroll)
    window.removeEventListener("resize", this.onResize)
    this.map.remove()
  },

  // -- Reading the cards

  cards(day) {
    return [...this.el.querySelectorAll(`[data-signup-item][data-day="${day}"]`)]
  },

  // Neighbourhood shapes by id, for deliveries that hide their address.
  readAreas() {
    if (this.el.dataset.areas === this.areasJson) return
    this.areasJson = this.el.dataset.areas
    this.areas = JSON.parse(this.areasJson || "{}")
    for (const area of Object.values(this.areas)) area.bounds = L.geoJSON(area.outline).getBounds()
  },

  // Where a card goes on the map: its pickup spot, or the neighbourhood it's somewhere in
  // (`area`, placed at a point inside it). Null if it has neither.
  place(card) {
    const { lat, lng, area } = card.dataset
    if (lat && lng) return { key: `${Number(lat).toFixed(5)},${Number(lng).toFixed(5)}`, latlng: [Number(lat), Number(lng)] }
    const shape = area && this.areas[area]
    return shape ? { key: `area-${area}`, latlng: [shape.lat, shape.lng], area: shape } : null
  },

  // The pickup spots and shaded neighbourhoods for `cards`, each with its cards in time order.
  spotsOf(cards) {
    const spots = new Map()
    for (const card of cards) {
      const place = this.place(card)
      if (!place) continue
      if (!spots.has(place.key)) spots.set(place.key, { ...place, cards: [] })
      spots.get(place.key).cards.push(card)
    }
    return [...spots.values()]
  },

  spots(day) {
    return this.spotsOf(this.cards(day))
  },

  // -- Events

  handleClick(e) {
    const pick = e.target.closest("[data-pick]")
    if (pick) return this.select(pick.dataset.pick, { fromMap: true })

    const more = e.target.closest("[data-more]")
    if (more) {
      this.expanded = more.dataset.more
      return this.drawPins()
    }

    const dayButton = e.target.closest("[data-day-button]")
    if (dayButton) return this.jumpTo(dayButton.dataset.dayButton, true)

    const select = e.target.closest("[data-select]")
    if (select) this.select(select.closest("[data-signup-item]").id, { fromMap: false })
  },

  select(id, { fromMap }) {
    const card = document.getElementById(id)
    if (!card) return
    const place = this.place(card)
    if (place) this.lastPicked[place.key] = id
    this.expanded = null
    // A card from the next day can be on screen below the current one; picking it makes it the day.
    if (card.dataset.day !== this.day) this.setDay(card.dataset.day, { keepSelection: true })
    this.selected = id
    this.applySelection()
    this.drawPins()

    if (fromMap) {
      // Bring the card into view without the scroll spy treating it as a day change.
      this.lockUntil = Date.now() + 900
      card.scrollIntoView({ block: "center", behavior: "smooth" })
    } else if (place) {
      const latlng = L.latLng(place.latlng)
      if (!this.map.getBounds().pad(-0.15).contains(latlng)) this.map.panTo(latlng)
    }
  },

  clear() {
    if (!this.selected && !this.expanded) return
    this.selected = null
    this.expanded = null
    this.applySelection()
    this.drawPins()
  },

  applySelection() {
    for (const card of this.el.querySelectorAll("[data-signup-item]")) {
      const on = card.id === this.selected
      card.toggleAttribute("data-selected", on)
      card.querySelector("[data-select]")?.setAttribute("aria-pressed", on ? "true" : "false")
    }
  },

  // -- Days and scrolling

  // Phones: the sticky day strip and map cover the top of the viewport. Wide screens: the
  // list column fills the window below the header and only its day strip sticks. Day
  // headings stick just below whichever it is.
  measure() {
    if (this.wide.matches) {
      const top = this.el.getBoundingClientRect().top + window.scrollY
      this.el.style.setProperty("--signup-desk-h", `${Math.max(480, window.innerHeight - top - 24)}px`)
      this.stickyTop = this.deskStrip.offsetHeight
    } else {
      this.stickyTop = this.panel.offsetHeight
    }
    this.el.style.setProperty("--signup-sticky-top", `${this.stickyTop}px`)
  },

  // Top of the visible part of the scrolling list, in viewport coordinates.
  scrollTop() {
    return this.wide.matches ? this.list.getBoundingClientRect().top : 0
  },

  // The day whose heading has reached the top of the list is the map's day.
  spy() {
    if (Date.now() < this.lockUntil) return
    const top = this.scrollTop() + this.stickyTop
    let current = null
    for (const section of this.el.querySelectorAll("[data-day-section]")) {
      if (!current || section.getBoundingClientRect().top - top <= 8) current = section.id
    }
    // Only when the heading at the top changes: selecting a card from a day further down
    // makes that the map's day, and scrolling a little shouldn't switch it back.
    if (!current || current === this.spied) return
    this.spied = current
    this.setDay(current)
  },

  jumpTo(day, smooth) {
    const section = document.getElementById(day)
    if (!section) return
    this.measure()
    const offset = section.getBoundingClientRect().top - this.scrollTop() - this.stickyTop
    // Ignore the spy while the jump animates, so the map doesn't flick through the days in between.
    this.lockUntil = Date.now() + (smooth ? 900 : 200)
    const behavior = smooth ? "smooth" : "auto"
    if (this.wide.matches) this.list.scrollTo({ top: this.list.scrollTop + offset, behavior })
    else window.scrollTo({ top: window.scrollY + offset, behavior })
    this.setDay(day)
  },

  setDay(day, { instant = false, keepSelection = false } = {}) {
    if (day === this.day) return
    this.day = day
    this.hovered = null
    if (!keepSelection) this.selected = null
    this.expanded = null
    this.applySelection()
    this.markDay()

    if (instant) {
      this.drawPins()
      this.fit()
      return
    }
    // Pins and shaded neighbourhoods fade out and back in together.
    const panes = [this.map.getPane("markerPane"), this.map.getPane("overlayPane")]
    for (const pane of panes) {
      pane.style.transition = `opacity ${FADE_MS}ms ease`
      pane.style.opacity = "0"
    }
    clearTimeout(this.fadeTimer)
    this.fadeTimer = setTimeout(() => {
      this.drawPins()
      this.fit()
      for (const pane of panes) pane.style.opacity = "1"
    }, FADE_MS)
  },

  markDay() {
    for (const button of this.el.querySelectorAll("[data-day-button]")) {
      const on = button.dataset.dayButton === this.day
      if (on) {
        button.setAttribute("aria-current", "true")
        this.dayLabel.textContent = button.dataset.label
      } else {
        button.removeAttribute("aria-current")
      }
    }
  },

  // Frame the day's pickups. A day with none shows the area of the rest of the week's
  // pickups (or downtown Toronto if the week is empty) so the map is never left without a view.
  spotsSignature() {
    return `${this.day}:${this.spots(this.day).map((s) => s.key).join(";")}`
  },

  fit() {
    this.fittedSignature = this.spotsSignature()
    let spots = this.spots(this.day)
    if (spots.length === 0) spots = this.spotsOf(this.el.querySelectorAll("[data-signup-item]"))

    // A shaded neighbourhood is framed whole.
    const bounds = L.latLngBounds([])
    for (const spot of spots) bounds.extend(spot.area ? spot.area.bounds : spot.latlng)

    if (spots.length === 0) this.map.setView(TORONTO, 12)
    else if (spots.length === 1 && !spots[0].area) this.map.setView(spots[0].latlng, 15)
    else this.map.fitBounds(bounds, { padding: [36, 36], maxZoom: 15 })
  },

  // -- Pins

  drawPins() {
    this.pins.clearLayers()
    this.shapes.clearLayers()
    for (const spot of this.spots(this.day)) {
      // One entry per program at this spot.
      const programs = []
      for (const card of spot.cards) if (!programs.some((p) => p.dataset.name === card.dataset.name)) programs.push(card)

      const holdsSelection = spot.cards.some((c) => c.id === this.selected)
      const open = programs.length > 1 && (holdsSelection || this.expanded === spot.key)
      const isOn = (card) => spot.cards.some((c) => c.id === this.selected && c.dataset.name === card.dataset.name)
      const hoveredCard = spot.cards.find((c) => c.id === this.hovered)
      const isWarm = (card) => !!hoveredCard && hoveredCard.dataset.name === card.dataset.name
      const pill = (card) => {
        const on = isOn(card)
        const where = spot.area ? `, somewhere in ${spot.area.name}` : card.dataset.address ? ` at ${card.dataset.address}` : ""
        const label = `${card.dataset.name}${where}`
        const look = on ? PILL_ON : isWarm(card) ? PILL_WARM : spot.area ? PILL_AREA : PILL_IDLE
        return `<button type="button" data-pick="${esc(card.id)}" aria-pressed="${on}" aria-label="${esc(label)}" class="${PILL} ${look}">${esc(card.dataset.code)}</button>`
      }

      let row
      if (open || programs.length === 1) {
        row = programs.map(pill).join("")
      } else {
        // Closed: the program being pointed at in the list, else the one last picked here, else the earliest, plus "+N".
        const shown =
          programs.find((c) => isWarm(c)) || programs.find((c) => c.id === this.lastPicked[spot.key]) || programs[0]
        const more = programs.length - 1
        row = `<span class="relative inline-flex">${pill(shown)}<button type="button" data-more="${esc(spot.key)}" aria-label="Show ${more} more here" class="absolute -top-2.5 -right-3 flex items-center justify-center min-w-5 h-5 px-1 rounded-full border-2 border-base-100 bg-neutral text-neutral-content text-[10px] font-bold cursor-pointer">+${more}</button></span>`
      }

      const soloOn = programs.length === 1 && isOn(programs[0])
      const foot = open
        ? `<span class="w-0.5 h-2.5 -mt-0.5 bg-primary"></span><span class="size-2.5 -mt-1 rounded-full border-2 border-base-100 bg-primary shadow"></span>`
        : `<span class="size-2 -mt-2.5 rotate-45 border-r border-b ${soloOn ? "bg-primary border-primary" : "bg-base-100 border-base-content/15"}"></span>`

      // A pin points at its spot. A neighbourhood's pills sit inside its shape with no
      // pointer, so they don't read as "it's exactly here".
      let html = `<div class="signup-pin-body flex flex-col items-center gap-1"><div class="flex items-center gap-1">${row}</div>${foot}</div>`
      if (spot.area) {
        html = `<div class="signup-area-body flex flex-col items-center gap-0.5"><div class="flex items-center gap-1">${row}</div><span class="signup-area-name text-xs font-bold tracking-wide uppercase text-primary">${esc(spot.area.name)}</span></div>`
        L.geoJSON(spot.area.outline, {
          className: holdsSelection || hoveredCard ? "signup-area signup-area-on" : "signup-area",
          interactive: false,
        }).addTo(this.shapes)
      }
      L.marker(spot.latlng, {
        icon: L.divIcon({ className: "signup-pin", html, iconSize: null }),
        keyboard: false,
        zIndexOffset: hoveredCard ? 1500 : holdsSelection ? 1000 : this.expanded === spot.key ? 500 : 0,
      }).addTo(this.pins)
    }
  },
}

export default SignupWeek
