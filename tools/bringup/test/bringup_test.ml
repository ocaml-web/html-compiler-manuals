open Soup
open Bringup_lib

let test_versions () =
  let open Version_config in
  assert (supported "4.11");
  assert (supported "4.00");
  assert (supported "3.12");
  assert (supported "3.07");
  assert (not (supported "3.06"));
  assert (not (supported "4.12"));
  assert ((for_version "4.11").has_compilerlibref);
  assert (not (for_version "4.07").has_compilerlibref);
  assert ((for_version "3.12").encoding = Iso_8859_1)

let test_css_tables () =
  let css count =
    List.init count (fun i -> Printf.sprintf ".c%03d{font-family:monospace}" i)
    |> String.concat "\n" in
  List.iter (fun count -> assert (List.length (Css_normalize.parse_css (css count)) = count))
    [25; 28; 33];
  let rules = Css_normalize.parse_css
      ".c004{font-family:monospace;color:blue}.c010{font-style:italic;color:maroon}" in
  let classes = List.map Css_normalize.semantic_classes rules in
  assert (classes = [["syntax-token"]; ["nonterminal"]])

(* Every Hevea rule of a real stylesheet must keep its exact declarations:
   either through a semantic class defined by exactly the same declarations,
   or through a class of its own. Two rules sharing a class with different
   declarations let the later one restyle the other's elements. *)
let test_css_no_collisions () =
  let css = Fs.read_file "fixtures/4.01-manual.css" in
  let rules = Css_normalize.parse_css css in
  assert (List.length rules > 30);
  let classes_of name =
    Css_normalize.semantic_classes (List.find (fun rule -> rule.Css_normalize.name = name) rules) in
  (* Top-left cells wrap; only c030 adds nowrap. *)
  assert (classes_of "c027" = ["hevea-c027"]);
  (* Red italic and small italic text keep their colour and size. *)
  assert (classes_of "c015" = ["hevea-c015"]);
  assert (classes_of "c016" = ["hevea-c016"]);
  let owners = Hashtbl.create 64 in
  List.iter (fun rule ->
      List.iter (fun class_name ->
          if String.starts_with ~prefix:Css_normalize.hevea_prefix class_name then begin
            assert (not (Hashtbl.mem owners class_name));
            Hashtbl.add owners class_name rule.Css_normalize.name
          end)
        (Css_normalize.semantic_classes rule)) rules;
  let generated = Css_normalize.compatibility_css css in
  Hashtbl.iter (fun class_name _ ->
      let selector = "." ^ class_name ^ " {" in
      let first = Str.search_forward (Str.regexp_string selector) generated 0 in
      assert (
        try ignore (Str.search_forward (Str.regexp_string selector) generated (first + 1)); false
        with Not_found -> true))
    owners

let test_legacy_tags () =
  let soup = Soup.parse "<FONT COLOR=blue><TT>x</TT></FONT><I>y</I><B>z</B>" in
  Css_normalize.normalize_legacy soup;
  assert (soup $$ "span.syntax-token span.font-tt" |> Soup.to_list <> []);
  assert (soup $$ "span.font-it" |> Soup.to_list <> []);
  assert (soup $$ "span.font-bold" |> Soup.to_list <> [])

let with_temp_file contents f =
  let path = Filename.temp_file "bringup-test" ".html" in
  Fs.write_file path contents;
  Fun.protect ~finally:(fun () -> Sys.remove path) (fun () -> f path)

let with_temp_dir f =
  let dir = Filename.temp_file "bringup-test" "" in
  Sys.remove dir;
  Unix.mkdir dir 0o700;
  Fun.protect ~finally:(fun () -> Fs.remove_tree dir) (fun () -> f dir)

let test_encoding_and_toc () =
  with_temp_file "<p>caf\233</p>" (fun path ->
      let soup = Html.read Version_config.Iso_8859_1 path in
      assert (Soup.texts soup |> String.concat "" = "café"));
  let toc = Soup.parse {|<ul class="toc"><li class="li-toc"><a href="chapter.html">Chapter 1 Example</a></li></ul>|} in
  let cfg = Version_config.for_version "4.11" in
  assert (toc $? Manual.toc_selector cfg <> None);
  let titles = Manual.title_table toc in
  assert (Hashtbl.find titles "chapter.html" = "Example");
  assert (Manual.clean_nav_title "Chapter 2\u{2003}The module system" = "The module system");
  assert (Manual.clean_nav_title "Part\u{2004}\u{200D}I An introduction" = "An introduction");
  assert (Manual.toc_selector (Version_config.for_version "4.06") = "ul.ftoc1")

(* Legacy pages declare their charset; it must not decode the text a second
   time once it is UTF-8. *)
let test_declared_charset () =
  let page charset body =
    Printf.sprintf {|<html><head><meta http-equiv="Content-Type" content="text/html; charset=%s"></head><body><p>%s</p></body></html>|} charset body in
  List.iter (fun (encoding, charset, body, expected) ->
      with_temp_file (page charset body) (fun path ->
          let text = Html.read encoding path |> Soup.texts |> String.concat "" in
          assert (text = expected)))
    [Version_config.Us_ascii, "US-ASCII", "a &#X2223; b", "a \u{2223} b";
     Version_config.Iso_8859_1, "iso-8859-1", "R\233my &#X2223;", "R\u{e9}my \u{2223}";
     Version_config.Utf_8, "utf-8", "R\u{e9}my \u{2223}", "R\u{e9}my \u{2223}"]

let test_mojibake () =
  List.iter (fun text -> assert (Verify.mojibake text = None))
    ["plain ASCII"; "Didier R\u{e9}my, J\u{e9}r\u{f4}me Vouillon"; "a \u{2223} b";
     "\u{ab} Previous"; "Next \u{bb}"; "\u{2003}\u{2004}\u{200D}"; "\u{c9}t\u{e9}"];
  assert (Verify.mojibake "a \u{e2}\u{2c6}\u{a3} b" = Some "\u{e2}\u{2c6}\u{a3}");
  assert (Verify.mojibake "caf\u{c3}\u{a9}" = Some "\u{c3}\u{a9}");
  assert (Verify.mojibake "\u{e2}\u{20ac}\u{2122}" = Some "\u{e2}\u{20ac}\u{2122}")

(* The landing-page sidebar is cloned from the raw table of contents; its
   Hevea classes must be normalized like page content, or they pick up the
   reference stylesheet's unrelated rules of the same name. *)
let test_sidebar_classes () =
  let cfg = Version_config.for_version "4.11" in
  let rules = Css_normalize.parse_css ".c003{font-family:monospace}" in
  let toc = Soup.parse {|<ul class="toc"><li class="li-toc"><a href="libref/Stdlib.html">Module <span class="c003">Stdlib</span></a></li></ul>|} in
  let sidebar = Manual.create_sidebar cfg rules "index.html" "The OCaml Manual" None toc (Soup.parse "") in
  assert (sidebar $$ ".c003" |> Soup.to_list = []);
  assert (sidebar $$ "a[href='api/Stdlib.html'] span.font-tt" |> Soup.to_list <> [])

let test_index_extraction () =
  let soup = Soup.parse {|<html><body><div class="maintitle"><h1>OCaml</h1><span>March ‍25, 2024</span><span>Copyright © 2024 INRIA</span></div><blockquote class="quote">This manual is also available in <a href="manual.pdf">PDF</a>.</blockquote><blockquote class="quote">Hevea footer</blockquote></body></html>|} in
  Manual.convert_index (Version_config.for_version "4.11") soup;
  assert (soup $$ "div.maintitle h3" |> Soup.to_list <> []);
  assert (soup $$ "div.copyright" |> Soup.to_list <> []);
  assert (soup $$ "blockquote" |> Soup.to_list = [])

let test_api_signature () =
  with_temp_dir (fun dir ->
      Fs.write_file (Filename.concat dir "List.html")
        {|<html><body><pre><span id="VALx"><span class="keyword">val</span> x</span> : <code class="type">int -&gt; string</code></pre></body></html>|};
      match Api.signature dir "List.html" "VALx" with
      | Some (_, plain) -> assert (plain = "int -> string")
      | None -> assert false)

let stale_link_errors root =
  Verify.verify root
  |> List.filter (fun error ->
      try ignore (Str.search_forward (Str.regexp_string "stale API link") error 0); true
      with Not_found -> false)

(* A trailing slash, as added by shell completion, must not disable the
   checks that apply to pages directly under the root. *)
let test_verify_root_spelling () =
  with_temp_dir (fun dir ->
      Fs.write_file (Filename.concat dir "navigation.js") "";
      Fs.write_file (Filename.concat dir "index.html")
        {|<html><head><script src="navigation.js"></script></head><body><header id="sidebar"></header><div id="sidebar-button"></div><a href="libref/List.html">List</a></body></html>|};
      assert (List.length (stale_link_errors dir) = 1);
      assert (List.length (stale_link_errors (dir ^ "/")) = 1);
      assert (List.length (stale_link_errors (dir ^ "//")) = 1))

(* Without node, the JavaScript check must fail rather than pass unrun. *)
let test_node_missing () =
  let path = Sys.getenv_opt "PATH" in
  with_temp_dir (fun empty ->
      Unix.putenv "PATH" empty;
      Fun.protect ~finally:(fun () -> Unix.putenv "PATH" (Option.value ~default:"" path))
        (fun () -> assert (Verify.node_check "index.js" = Error Verify.node_missing)))

let () =
  test_versions ();
  test_css_tables ();
  test_css_no_collisions ();
  test_legacy_tags ();
  test_encoding_and_toc ();
  test_declared_charset ();
  test_mojibake ();
  test_sidebar_classes ();
  test_index_extraction ();
  test_api_signature ();
  test_verify_root_spelling ();
  test_node_missing ()
