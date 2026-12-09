# html-compiler-manuals
HTML pages for the OCaml compiler manuals for the different OCaml versions - these are served by OCaml.org

## Structure of the Repository

For every compiler version, a folder exists that contain the HTML manual pages to be served by OCaml.org.

The compiler manual HTML pages will be checked out by OCaml.org's Dockerfile and served as static files.

Note: The script file works from OCaml compiler variant 5.3 onwards.

Manuals for OCaml 3.07 to 4.11 are converted to the current layout by `tools/bringup`; see [its README](tools/bringup/README.md).
