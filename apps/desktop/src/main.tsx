import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App'
import Quick from './Quick'

const quick = location.hash === '#rapide'
document.documentElement.classList.toggle('quick', quick)
// Un logiciel de bureau n'a pas le menu « Actualiser » d'une page web
addEventListener('contextmenu', (e) => { if (!(e.target as Element).closest('input, textarea')) e.preventDefault() })
createRoot(document.getElementById('root')!).render(<StrictMode>{quick ? <Quick /> : <App />}</StrictMode>)
