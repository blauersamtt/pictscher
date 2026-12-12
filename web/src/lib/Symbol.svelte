<script lang="ts" module>
	/** Linien-Symbole, 24er-Raster, 1.75 Strich (passt zu Geist). */
	const PFADE = {
		ordner: 'M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V18a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z',
		familie: 'M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM2.5 20a6.5 6.5 0 0 1 13 0M16 4.3a3.5 3.5 0 0 1 0 6.4M18.5 14.2A6.5 6.5 0 0 1 21.5 20',
		extern: 'M4 6h16v12H4zM4 10h16M8 14h4',
		geteilt: 'M8.5 12a3 3 0 1 1 0-.01M18 7a3 3 0 1 1 0-.01M18 20a3 3 0 1 1 0-.01M10.6 10.6l4.8-2.4M10.6 13.4l4.8 2.4',
		zeitleiste: 'M4 5h16M4 12h16M4 19h10',
		stern: 'M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8-5.2-2.7-5.2 2.7 1-5.8L3.5 9.7l5.9-.9z',
		papierkorb: 'M4 7h16M9 7V4.5h6V7M6 7l1 13h10l1-13M10 11v6M14 11v6',
		einstellungen: 'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6ZM19 12a7 7 0 0 0-.1-1.2l2-1.6-2-3.4-2.4 1a7 7 0 0 0-2-1.2L14 3h-4l-.5 2.6a7 7 0 0 0-2 1.2l-2.4-1-2 3.4 2 1.6a7 7 0 0 0 0 2.4l-2 1.6 2 3.4 2.4-1a7 7 0 0 0 2 1.2L10 21h4l.5-2.6a7 7 0 0 0 2-1.2l2.4 1 2-3.4-2-1.6c.1-.4.1-.8.1-1.2Z',
		plus: 'M12 5v14M5 12h14',
		ordnerPlus: 'M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V18a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM12 11v6M9 14h6',
		hochladen: 'M12 16V4M7 9l5-5 5 5M4 16v3a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-3',
		herunterladen: 'M12 4v12M7 11l5 5 5-5M4 16v3a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-3',
		mehr: 'M5 12h.01M12 12h.01M19 12h.01',
		links: 'M15 5l-7 7 7 7',
		rechts: 'M9 5l7 7-7 7',
		schliessen: 'M6 6l12 12M18 6L6 18',
		info: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM12 11v5M12 8h.01',
		verschieben: 'M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V18a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM10 14h6M13.5 11.5L16 14l-2.5 2.5',
		umbenennen: 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4',
		freigeben: 'M8.5 12a3 3 0 1 1 0-.01M18 7a3 3 0 1 1 0-.01M18 20a3 3 0 1 1 0-.01M10.6 10.6l4.8-2.4M10.6 13.4l4.8 2.4',
		haken: 'M5 12.5l4.5 4.5L19 7.5',
		auswahl: 'M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2zM8.5 12l2.5 2.5 4.5-5',
		menue: 'M4 7h16M4 12h16M4 17h16',
		abmelden: 'M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3M10 8l-4 4 4 4M6 12h10',
		video: 'M9 7.5v9l7.5-4.5z',
		pause: 'M9 6.5v11M15 6.5v11',
		diashow: 'M3.5 5.5h17v13h-17zM10 9v6l5-3z',
		wiederherstellen: 'M4 12a8 8 0 1 0 2.4-5.7M4 4v4h4',
		bild: 'M4 5h16v14H4zM4 15l4.5-4.5 4 4 2.5-2.5L20 17M15.5 9h.01',
		suchen: 'M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14ZM20 20l-4-4',
		sonne: 'M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4',
		mond: 'M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5Z',
		person: 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM4.5 20.5a7.5 7.5 0 0 1 15 0',
		ort: 'M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11ZM12 12.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5Z',
		duplikat: 'M8 8h11v11H8zM5 16V5h11',
		ki: 'M12 3l1.8 4.6L18.5 9.5l-4.7 1.9L12 16l-1.8-4.6L5.5 9.5l4.7-1.9zM18.5 15l.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9z',
		zusammen: 'M7 4v5a5 5 0 0 0 5 5 5 5 0 0 0 5-5V4M12 14v6',
		auge: 'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12ZM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z',
		augeZu: 'M3 3l18 18M10.6 6a9.5 9.5 0 0 1 1.4-.1C18 5.9 21.5 12 21.5 12a17 17 0 0 1-3 3.6M6.6 6.7A16.6 16.6 0 0 0 2.5 12S6 18.5 12 18.5a9 9 0 0 0 4.6-1.2M9.9 9.9a3 3 0 0 0 4.2 4.2',
		wolke: 'M7 19a4.5 4.5 0 0 1-.6-9 6 6 0 0 1 11.5-1A4.5 4.5 0 0 1 17.5 19zM12 16v-6M9.5 12.5 12 10l2.5 2.5',
		oeffnen: 'M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5',
		statistik: 'M4 20h16M7 16v-4M12 16V6M17 16v-7',
		system: 'M3 12h4l2.5-6 5 12 2.5-6h4'
	} as const;
	export type SymbolName = keyof typeof PFADE;
</script>

<script lang="ts">
	let { name, groesse = 20, gefuellt = false }: { name: SymbolName; groesse?: number; gefuellt?: boolean } = $props();
</script>

<svg
	width={groesse}
	height={groesse}
	viewBox="0 0 24 24"
	fill={gefuellt ? 'currentColor' : 'none'}
	stroke="currentColor"
	stroke-width="1.75"
	stroke-linecap="round"
	stroke-linejoin="round"
	aria-hidden="true"
>
	<path d={PFADE[name]} />
</svg>

<style>
	svg {
		flex: none;
		display: block;
	}
</style>
