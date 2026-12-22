type encoding = Utf_8 | Us_ascii | Iso_8859_1
type toc_kind = Ul_toc | Ul_ftoc

type t = {
  version : string;
  encoding : encoding;
  has_compilerlibref : bool;
  toc_kind : toc_kind;
  index_title_selector : string;
  legacy_hevea_tags : bool;
}

(* The current manual whose assets and layout legacy manuals are upgraded to. *)
let reference_version = "5.5"

let parse_version version =
  match String.split_on_char '.' version with
  | [major; minor] when major = "3" || major = "4" ->
      (try int_of_string major, int_of_string minor with Failure _ -> -1, -1)
  | _ -> -1, -1

let supported version =
  let major, minor = parse_version version in
  (major = 3 && minor >= 7 && minor <= 12) || (major = 4 && minor >= 0 && minor <= 11)

let for_version version =
  if not (supported version) then
    invalid_arg ("unsupported OCaml manual version: " ^ version);
  let major, minor = parse_version version in
  let old_layout = major = 3 || (major = 4 && minor <= 6) in
  {
    version;
    encoding =
      (if major = 3 then Iso_8859_1
       else if minor <= 7 then Us_ascii else Utf_8);
    has_compilerlibref = major = 4 && minor >= 8;
    toc_kind = if old_layout then Ul_ftoc else Ul_toc;
    index_title_selector = if old_layout then "div.center" else "div.maintitle";
    legacy_hevea_tags = major = 3 || (major = 4 && minor = 0);
  }
