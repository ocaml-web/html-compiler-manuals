let ( // ) = Filename.concat

let copy_named reference_root names target_dir =
  List.iter
    (fun name -> Fs.copy_file (reference_root // name) (target_dir // name))
    names

(* Semantic classes produced by [Css_normalize]; rules that keep their own
   declarations are emitted by [Css_normalize.compatibility_css]. *)
let compatibility_css = {|/* Compatibility for Hevea-generated manual pages. */
.font-bold { font-weight: bold; }
.font-tt { font-family: monospace; }
.font-it { font-style: italic; }
.font-sl { font-style: oblique; }
.syntax-token { font-family: monospace; color: blue; }
.nonterminal { font-style: italic; color: maroon; }
.legacy-blue { color: blue; }
.osvariant { font-family: sans-serif; }
.center { text-align: center; margin-left: auto; margin-right: auto; }
.caml-input .ocamlprompt { color: #006000; font-weight: bold; }
|}

let install_reference ~reference_root ~dst ~has_compilerlibref ~legacy_css =
  let reference = reference_root // Version_config.reference_version in
  copy_named reference ["scroll.js"; "navigation.js"; "colour-logo.svg"] dst;
  Fs.copy_file (reference // "api" // "favicon.ico") (dst // "favicon.ico");
  let manual_css = Fs.read_file (reference // "manual.css") in
  Fs.write_file (dst // "manual.css")
    (manual_css ^ compatibility_css ^ "\n" ^ Css_normalize.compatibility_css legacy_css);
  let api_assets = ["style.css"; "search.js"; "scroll.js"; "navigation.js"; "colour-logo.svg"; "favicon.ico"] in
  copy_named (reference // "api") api_assets (dst // "api");
  if has_compilerlibref then
    copy_named (reference // "api" // "compilerlibref") api_assets (dst // "api" // "compilerlibref")
