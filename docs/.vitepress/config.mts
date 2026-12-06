import { withMermaid } from 'vitepress-plugin-mermaid'
import apiSidebar from '../api/_sidebar.json'

// one sidebar for every page but the API, in reading order: the "previous" and "next" links at the bottom of a page
// follow it, so the documentation reads from the first page to the last
const docs = [
  {
    text: 'Start here',
    items: [
      { text: 'Introduction', link: '/guide/' },
      { text: 'Installation', link: '/guide/installation' },
    ],
  },
  {
    text: 'Tutorial',
    items: [
      { text: 'Overview',                     link: '/manual/' },
      { text: '1. A first string',            link: '/manual/tutorial/01-first-string' },
      { text: '2. Cleaning and transforming', link: '/manual/tutorial/02-cleaning' },
      { text: '3. Splitting and joining',     link: '/manual/tutorial/03-splitting' },
      { text: '4. Numbers',                   link: '/manual/tutorial/04-numbers' },
      { text: '5. Files and paths',           link: '/manual/tutorial/05-files' },
      { text: '6. A polished report',         link: '/manual/tutorial/06-report' },
      { text: '7. Patterns',                  link: '/manual/tutorial/07-patterns' },
      { text: '8. Unicode text',              link: '/manual/tutorial/08-unicode' },
    ],
  },
  {
    text: 'Recipes',
    items: [
      { text: 'Cookbook', link: '/manual/cookbook' },
    ],
  },
  {
    text: 'Reference',
    items: [
      { text: 'Feature map',         link: '/guide/features' },
      { text: 'Strings and I/O',     link: '/guide/basic-io' },
      { text: 'String Manipulation', link: '/guide/string-manipulation' },
      { text: 'Numbers',             link: '/guide/numbers' },
      { text: 'Unicode and UTF-8',   link: '/guide/unicode' },
      { text: 'Regular Expressions', link: '/guide/regex' },
      { text: 'Files and Paths',     link: '/guide/advanced' },
      { text: 'Methods Summary',     link: '/guide/api-reference' },
    ],
  },
  {
    text: 'Project',
    items: [
      { text: 'Comparison',   link: '/guide/comparison' },
      { text: 'Changelog',    link: '/guide/changelog' },
      { text: 'Contributing', link: '/guide/contributing' },
    ],
  },
]

export default withMermaid({
  title: 'StringiFor Documentation',
  description: 'Strings Fortran Manipulator with steroids',
  base: '/StringiFor/',
  head: [
    ['link', { rel: 'icon', type: 'image/svg+xml', href: '/StringiFor/favicon/favicon.svg' }],
    ['link', { rel: 'icon', type: 'image/png', sizes: '32x32', href: '/StringiFor/favicon/favicon-32.png' }],
    ['link', { rel: 'apple-touch-icon', sizes: '180x180', href: '/StringiFor/favicon/favicon-180.png' }],
    ['meta', { name: 'theme-color', content: '#f4efe8', media: '(prefers-color-scheme: light)' }],
    ['meta', { name: 'theme-color', content: '#100e15', media: '(prefers-color-scheme: dark)' }],
    // the fonts of the identity: Inter ships with VitePress, Shippori Mincho is only the hero name
    ['link', { rel: 'preconnect', href: 'https://fonts.googleapis.com' }],
    ['link', { rel: 'preconnect', href: 'https://fonts.gstatic.com', crossorigin: '' }],
    ['link', { rel: 'stylesheet', href: 'https://fonts.googleapis.com/css2?family=Shippori+Mincho:wght@800&text=StringiFor&display=swap' }],
    ['link', { rel: 'stylesheet', href: 'https://fonts.googleapis.com/css2?family=JetBrains+Mono:wght@400;700&display=swap' }],
  ],
  // the Open Graph card: the preview social sites and chats show for a link to these pages; the image,
  // docs/public/og.png, is made by scripts/og_card.py (and is also the GitHub social preview)
  transformHead({ pageData, siteData }) {
    const site = `https://szaghi.github.io${siteData.base}`
    const page = pageData.relativePath.replace(/(^|\/)index\.md$/, '$1').replace(/\.md$/, '.html')
    const title = pageData.title && pageData.title !== siteData.title ? `${pageData.title} | ${siteData.title}` : siteData.title
    return [
      ['meta', { property: 'og:type', content: 'website' }],
      ['meta', { property: 'og:site_name', content: siteData.title }],
      ['meta', { property: 'og:title', content: title }],
      ['meta', { property: 'og:description', content: pageData.description || siteData.description }],
      ['meta', { property: 'og:url', content: site + page }],
      ['meta', { property: 'og:image', content: `${site}og.png` }],
      ['meta', { property: 'og:image:width', content: '1280' }],
      ['meta', { property: 'og:image:height', content: '640' }],
      ['meta', { property: 'og:image:alt', content: `${siteData.title}: ${siteData.description}` }],
      ['meta', { name: 'twitter:card', content: 'summary_large_image' }],
    ]
  },
  markdown: {
    math: true,
    languages: ['fortran-free-form', 'fortran-fixed-form'],
    languageAlias: {
      'fortran': 'fortran-free-form',
      'f90': 'fortran-free-form',
      'f95': 'fortran-free-form',
      'f03': 'fortran-free-form',
      'f08': 'fortran-free-form',
      'f77': 'fortran-fixed-form',
    },
  },
  themeConfig: {
    logo: { light: '/favicon/favicon.svg', dark: '/favicon/favicon-dark.svg', alt: 'StringiFor' },
    siteTitle: 'StringiFor',
    socialLinks: [{ icon: 'github', link: 'https://github.com/szaghi/StringiFor' }],
    nav: [
      { text: 'Home', link: '/' },
      { text: 'Start here', link: '/guide/', activeMatch: '^/guide/(index|installation)' },
      { text: 'Tutorial', link: '/manual/tutorial/01-first-string', activeMatch: '^/manual/(index|tutorial/)' },
      { text: 'Cookbook', link: '/manual/cookbook', activeMatch: '^/manual/cookbook' },
      {
        text: 'Reference',
        link: '/guide/features',
        activeMatch: '^/guide/(features|basic-io|string-manipulation|numbers|unicode|regex|advanced|api-reference)',
      },
      { text: 'API', link: '/api/' },
      {
        text: 'Project',
        items: [
          { text: 'Comparison',   link: '/guide/comparison' },
          { text: 'Changelog',    link: '/guide/changelog' },
          { text: 'Contributing', link: '/guide/contributing' },
        ],
      },
    ],
    sidebar: {
      '/guide/': docs,
      '/manual/': docs,
      '/api/': [
        {
          text: 'API Reference',
          items: [
            { text: 'Overview', link: '/api/' },
          ],
        },
        ...apiSidebar,
      ],
    },
    search: {
      provider: 'local',
    },
  },
  mermaid: {},
  vite: {
    // Build with an explicit modern JS target so the docs compile regardless of
    // which mermaid/vitepress/esbuild versions npm resolves. Vite's default
    // es2020 target forces esbuild to down-level modern syntax (e.g. the
    // destructuring mermaid 11.16+ emits), which it refuses to do and the build
    // dies. es2022 needs no lowering and is within VitePress's browser floor.
    build: {
      target: 'es2022',
    },
  },
})
