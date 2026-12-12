/**
 * Svelte-Aktion: Das Element blendet einmal sanft ein, sobald es in den sichtbaren Bereich kommt.
 * Der Stil dazu steht in stil.css (.einblenden / .einblenden.da); bei «weniger Bewegung» erscheint es sofort.
 */
export function einblenden(knoten: HTMLElement) {
	knoten.classList.add('einblenden');
	if (typeof IntersectionObserver === 'undefined') {
		knoten.classList.add('da');
		return;
	}
	const beobachter = new IntersectionObserver(
		(eintraege) => {
			for (const e of eintraege) {
				if (!e.isIntersecting) continue;
				knoten.classList.add('da');
				beobachter.disconnect();
			}
		},
		{ rootMargin: '0px 0px -8% 0px' }
	);
	beobachter.observe(knoten);
	return { destroy: () => beobachter.disconnect() };
}
