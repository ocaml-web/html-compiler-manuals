# Version rollout

Every version below passed the bringup verification gate. It checks relative links and anchors, local assets,
UTF-8 output with no double-decoded text, manual/API navigation, API index row counts and JavaScript syntax,
and preserved notes and reference-manual archives.

| Version | Encoding | TOC layout | Compiler API | Result |
| --- | --- | --- | --- | --- |
| 4.11 | UTF-8 | ul.toc | Yes | Passed |
| 4.10 | UTF-8 | ul.toc | Yes | Passed |
| 4.09 | UTF-8 | ul.toc | Yes | Passed |
| 4.08 | UTF-8 | ul.toc | Yes | Passed |
| 4.07 | US-ASCII | ul.toc | No | Passed |
| 4.06 | US-ASCII | ul.ftoc1 | No | Passed |
| 4.05 | US-ASCII | ul.ftoc1 | No | Passed |
| 4.04 | US-ASCII | ul.ftoc1 | No | Passed |
| 4.03 | US-ASCII | ul.ftoc1 | No | Passed |
| 4.02 | US-ASCII | ul.ftoc1 | No | Passed |
| 4.01 | US-ASCII | ul.ftoc1 | No | Passed |
| 4.00 | US-ASCII | ul.ftoc1 | No | Passed |
| 3.12 | ISO-8859-1 | ul.ftoc1 | No | Passed |
| 3.11 | ISO-8859-1 | ul.ftoc1 | No | Passed |
| 3.10 | ISO-8859-1 | ul.ftoc1 | No | Passed |
| 3.09 | ISO-8859-1 | ul.ftoc1 | No | Passed |
| 3.08 | ISO-8859-1 | ul.ftoc1 | No | Passed |
| 3.07 | ISO-8859-1 | ul.ftoc1 | No | Passed |

Versions 3.12 through 4.11 were applied in place from `main` Git archives.
Versions 3.07 through 3.11 were built from official HTML manual archives, with
notes from the 3.07pl2, 3.08.4, 3.09.3, 3.10.2, and 3.11.2 source archives. Every build
passed its verification gate. The 3.07 and 3.08 archives have no `manual.css`, so the
converter uses the compatibility stylesheet without source overrides.
Headless Chrome inspection of 4.11 covered the landing page, `expr.html`,
`coreexamples.html`,
the API and compiler API indexes, `api/List.html`, and the landing page at a
narrow mobile width. The API search widget returned results for a `List.map`
query.
