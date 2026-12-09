<script lang="ts">
	import 'leaflet/dist/leaflet.css';
	import 'leaflet.markercluster/dist/MarkerCluster.css';
	import 'maplibre-gl/dist/maplibre-gl.css';
	// Der Hintergrund-Helfer der Vektorkarte, von Vite als eigene Datei gebaut
	import kartenWorker from 'maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url';
	import { onMount } from 'svelte';
	import { vorschauUrl } from './api';

	/**
	 * Karte mit allen Fotos, die GPS haben. Nahe Fotos werden zu Gruppen zusammengefasst;
	 * Klick auf eine Gruppe zoomt hinein, Klick auf ein Foto öffnet es.
	 * Kartenkacheln: OpenFreeMap (Vektorkarte aus OpenStreetMap-Daten; nur die Karte kommt aus dem
	 * Internet, keine Fotos gehen hinaus). Weil die Beschriftung erst im Browser entsteht, stehen Orte
	 * in der gewählten Sprache da und nicht in jeder Landesschrift.
	 */
	let { punkte, oeffnen }: { punkte: [string, number, number][]; oeffnen: (id: string) => void } = $props();

	let el: HTMLDivElement | undefined = $state();

	onMount(() => {
		let karte: import('leaflet').Map | undefined;
		let aus = false;
		(async () => {
			const L = (await import('leaflet')).default;
			(window as unknown as { L: typeof L }).L = L;
			await import('leaflet.markercluster');
			(await import('maplibre-gl')).setWorkerUrl(kartenWorker);
			await import('@maplibre/maplibre-gl-leaflet');
			if (aus || !el) return;
			karte = L.map(el, { zoomControl: true, worldCopyJump: true, maxZoom: 19 }).setView([46.8, 8.2], 7);
			const grund = L.maplibreGL({
				style: 'https://tiles.openfreemap.org/styles/liberty',
				attributionControl: false
			}).addTo(karte);
			karte.attributionControl.addAttribution(
				'<a href="https://openfreemap.org">OpenFreeMap</a> &copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
			);
			sprachePassen(grund.getMaplibreMap());

			const gruppe = L.markerClusterGroup({
				showCoverageOnHover: false,
				maxClusterRadius: 60,
				iconCreateFunction: (c) => {
					const erstes = c.getAllChildMarkers()[0] as unknown as { pzId: string };
					return L.divIcon({
						html: `<div class="pz-pin"><img src="${vorschauUrl({ id: erstes.pzId })}" alt=""><span>${c.getChildCount()}</span></div>`,
						className: '',
						iconSize: [52, 52]
					});
				}
			});
			for (const [id, br, la] of punkte) {
				const m = L.marker([br, la], {
					icon: L.divIcon({ html: `<div class="pz-pin"><img src="${vorschauUrl({ id })}" alt="" loading="lazy"></div>`, className: '', iconSize: [44, 44] })
				});
				(m as unknown as { pzId: string }).pzId = id;
				m.on('click', () => oeffnen(id));
				gruppe.addLayer(m);
			}
			karte.addLayer(gruppe);
			if (punkte.length) karte.fitBounds(gruppe.getBounds(), { padding: [30, 30], maxZoom: 14 });
		})();
		return () => {
			aus = true;
			karte?.remove();
		};
	});

	/**
	 * Ortsnamen in der Sprache der Oberfläche: name:de (bzw. fr/en), sonst der lateinische Name,
	 * erst zuletzt der Name in der Landesschrift.
	 */
	function sprachePassen(m: import('maplibre-gl').Map) {
		const lang = (document.documentElement.lang || 'de').slice(0, 2);
		const ausdruck: import('maplibre-gl').ExpressionSpecification = ['coalesce', ['get', `name:${lang}`], ['get', 'name:latin'], ['get', 'name_int'], ['get', 'name']];
		const anpassen = () => {
			for (const l of m.getStyle()?.layers ?? []) {
				if (l.type !== 'symbol') continue;
				const feld = m.getLayoutProperty(l.id, 'text-field');
				// Nur Beschriftungen mit Namen anfassen, keine Hausnummern oder Strassennummern
				if (feld && JSON.stringify(feld).includes('name')) m.setLayoutProperty(l.id, 'text-field', ausdruck);
			}
		};
		if (m.isStyleLoaded()) anpassen();
		else m.once('style.load', anpassen);
	}
</script>

<div class="karte" bind:this={el}></div>

<style>
	.karte {
		width: 100%;
		height: 100%;
		min-height: 320px;
		border-radius: var(--pz-radius-karte, 14px);
		overflow: hidden;
		background: var(--pz-flaeche-2);
	}
	:global(.pz-pin) {
		position: relative;
		width: 100%;
		height: 100%;
		border-radius: 10px;
		border: 2px solid #fff;
		box-shadow: 0 2px 8px rgb(0 0 0 / 0.35);
		overflow: hidden;
		background: #222;
	}
	:global(.pz-pin img) {
		width: 100%;
		height: 100%;
		object-fit: cover;
		display: block;
	}
	:global(.pz-pin span) {
		position: absolute;
		right: 2px;
		bottom: 2px;
		min-width: 20px;
		padding: 0 5px;
		border-radius: 10px;
		background: var(--pz-akzent, #ff8a3d);
		color: #111;
		font: 600 11px/18px var(--pz-font, sans-serif);
		text-align: center;
	}
</style>
