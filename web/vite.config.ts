import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { defineConfig } from 'vite';

export default defineConfig({
	plugins: [
		sveltekit({
			compilerOptions: {
				runes: ({ filename }) => (filename.split(/[/\\]/).includes('node_modules') ? undefined : true)
			},
			// Eine reine Browser-App: der Pictscher-Server liefert index.html für alle Pfade aus
			adapter: adapter({ fallback: 'index.html', strict: false })
		})
	],
	server: {
		port: 5173,
		// Entwicklung: API-Anfragen an den laufenden Pictscher-Server weiterreichen
		proxy: { '/api': 'http://localhost:3210' },
		// Die Design-Tokens liegen im Ordner brand/ (eine Quelle für Web, App und Brandbook)
		fs: { allow: ['..'] }
	}
});
