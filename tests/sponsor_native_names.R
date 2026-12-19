#!/usr/bin/env Rscript
# Native sponsor names (native_names.R) and renames (registry.R, registry_rename).
#
#   Rscript tests/sponsor_native_names.R
#
# Pure functions on small tables; no pipeline state is read or written.
suppressPackageStartupMessages({ library(dplyr); library(tibble) })
ROOT <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(ROOT, "helper_scripts", "llm_norm", "registry.R"))
source(file.path(ROOT, "helper_scripts", "sponsor_norm_pipeline", "native_names.R"))

fails <- 0L
check <- function(label, ok) {
  cat(if (isTRUE(ok)) "  ok    " else "  FAIL  ", label, "\n")
  if (!isTRUE(ok)) fails <<- fails + 1L
}
cand <- function(name, n = 1L, tier = 1L) tibble(name = name, n = n, tier = tier)

cat("== language and kind\n")
check("English: 'Aarhus University Hospital'", name_is_english("Aarhus University Hospital"))
check("not English: 'Hospital Universitario La Paz' (Spanish word order)", !name_is_english("Hospital Universitario La Paz"))
check("not English: 'Rigshospitalet'", !name_is_english("Rigshospitalet"))
check("native: 'Universitätsmedizin Göttingen' (accents folded, not split)", name_is_native("Universitätsmedizin Göttingen"))
check("kind: Universitätsmedizin is a hospital, not a university",
      name_kind("Universitätsmedizin Göttingen") == "hospital" && name_kind("University of Göttingen") == "university")

check("native: 'Herlev og Gentofte Hospital' (Danish 'og')", name_is_native("Herlev og Gentofte Hospital"))
check("kind: a medical school is a university", name_kind("Hannover Medical School") == "university")
cat("== native_pick\n")
p <- native_pick("Aarhus University Hospital", cand(c("Aarhus Universitetshospital", "Aarhus University Hospital"), c(6L, 20L)))
check("picks the native name over a more common English one", identical(p$name, "Aarhus Universitetshospital"))
p <- native_pick("University of Göttingen", cand("Universitätsmedizin Göttingen"))
check("a university is not renamed to its hospital", is.na(p$name) && grepl("another kind", p$why))
p <- native_pick("Aalborg Psychiatric Hospital", cand("Aalborg Universitetshospital"))
check("every distinctive English word must be matched (Psychiatric)", is.na(p$name))
p <- native_pick("Max Planck Institute of Psychiatry", cand("Max-Planck-Institut für Psychiatrie"))
check("a 4-letter prefix matches a translated word (Psychiatry / Psychiatrie)",
      identical(p$name, "Max-Planck-Institut für Psychiatrie"))
p <- native_pick("Technical University of Munich", cand("Technische Universität München"))
check("exonyms match (Munich / München)", identical(p$name, "Technische Universität München"))
p <- native_pick("European Myeloma Network", cand("Fondazione European Myeloma Network Italy"))
check("a candidate that contains the whole English name is a branch, not a native name",
      is.na(p$name) && grepl("own", p$why))
p <- native_pick("Medical University of Graz", cand(c("Medizinische Universitat Graz", "Medizinische Universität Graz"), c(5L, 2L)))
check("among spelling variants the accented one is shown", identical(p$name, "Medizinische Universität Graz"))
p <- native_pick("Leiden University Medical Center",
                 bind_rows(cand("Leids Universitair Medisch Centrum", 1L, 2L), cand("Leids Universitair Medisch Centrum LUMC", 9L, 1L)))
check("a lower tier wins over more votes in a higher tier", identical(p$name, "Leids Universitair Medisch Centrum LUMC"))
p <- native_pick("Odense University Hospital", cand(c("ODENSE UNIVERSITETSHOSPITAL", "Odense Universitetshospital, Afd. X")))
check("ALL-CAPS and comma strings are not names", is.na(p$name))
check("no candidates -> NA", is.na(native_pick("Herlev Hospital", cand(character()))$name))
p <- native_pick("Netherlands Cancer Institute", cand("Nederlands Kanker Instituut", 5L, 3L))
check("a model answer (tier 3) may translate descriptive words", identical(p$name, "Nederlands Kanker Instituut") && p$tier == 3)
p <- native_pick("Netherlands Cancer Institute", cand("Nederlands Kanker Instituut", 5L, 1L))
check("... a tier-1 candidate may not (every-word check)", is.na(p$name))
p <- native_pick("University of Cologne", cand("Uniklinik Köln", 5L, 3L))
check("a model answer still fails the kind check (university -> its hospital)", is.na(p$name))
p <- native_pick("Bispebjerg Hospital", cand("Bispebjerg hospital", 5L, 3L))
check("a model echo that differs only in case is not a rename", is.na(p$name))

cat("== registry_rename\n")
reg <- registry_empty() |> bind_rows(tibble(
  entity_id = c("ent_000001", "ent_000002", "ent_000003", "ent_000004", "ent_000005", "ent_000006"),
  canonical = c("Aarhus University Hospital", "Aarhus Universitetshospital", "Odense University Hospital",
                "Karolinska University Hospital", "Karolinska Universitetssjukhuset", "Karolinska Hospital"),
  entity_type = "hospital", decided_by = c("model", "model", "model", "human", "model", "model"),
  confidence = 1, merged_into = c(NA, "ent_000001", NA, NA, NA, NA)))
asg <- assignments_empty() |> bind_rows(tibble(
  raw_sponsor = c("Aarhus Univ Hosp", "Aarhus Universitetshospital", "Odense UH", "Karolinska", "Odense human"),
  entity_id = c("ent_000001", "ent_000001", "ent_000003", "ent_000004", "ent_000003"),
  decided_by = c("model", "model", "model", "human", "human"), confidence = 1))
out <- registry_rename(reg, asg, tibble(
  entity_id = c("ent_000001", "ent_000003", "ent_000004", "ent_000006", "ent_000001"),
  canonical = c("Aarhus Universitetshospital", "Odense Universitetshospital", "Karolinska Universitetssjukhuset",
                "Karolinska Universitetssjukhuset", "Aarhus Universitetshospital")))
r <- out$registry; live <- registry_live(r)
check("a merged-away row with the native name is revived, not duplicated",
      sum(r$canonical == "Aarhus Universitetshospital") == 1L &&
      is.na(r$merged_into[r$entity_id == "ent_000002"]) && r$merged_into[r$entity_id == "ent_000001"] == "ent_000002")
check("a new native name gets a new row with the old row's attributes",
      any(live$canonical == "Odense Universitetshospital") &&
      live$entity_type[live$canonical == "Odense Universitetshospital"] == "hospital")
check("the old row is merged into the new one",
      !is.na(r$merged_into[r$entity_id == "ent_000003"]))
check("model assignments follow; human assignments keep their entity",
      out$assignments$entity_id[out$assignments$raw_sponsor == "Aarhus Univ Hosp"] == "ent_000002" &&
      out$assignments$entity_id[out$assignments$raw_sponsor == "Odense human"] == "ent_000003")
check("a human-decided entity is refused", "human-decided" %in% out$refused$why)
check("a name live on another entity is refused (that is a merge)", "name belongs to another entity" %in% out$refused$why)
check("a repeated rename of the same entity is refused, not applied twice", "not a live entity" %in% out$refused$why)
check("renamed count", out$renamed == 2L)

acc <- registry_empty() |> bind_rows(tibble(
  entity_id = c("ent_000001", "ent_000002"), canonical = c("Universita degli Studi di Torino", "University of Turin"),
  entity_type = "university", decided_by = "model", confidence = 1, merged_into = NA_character_))
o2 <- registry_rename(acc, assignments_empty(), tibble(entity_id = "ent_000002", canonical = "Università degli Studi di Torino"))
check("a name live on another entity without its accents is that entity (no accent duplicate)",
      o2$renamed == 0L && identical(o2$refused$why, "name belongs to another entity"))
check("name_accent_key ignores accents, case, hyphens and spaces",
      name_accent_key("Fraunhofer-Gesellschaft") == name_accent_key("fraunhofer gesellschaft") &&
      name_accent_key("Všeobecná") == name_accent_key("Vseobecna"))
none <- registry_rename(reg, asg, tibble(entity_id = character(), canonical = character()))
check("no renames: refused still has a why column", "why" %in% names(none$refused) && !nrow(none$refused))

cat("== idempotence: a later materialise of the English name lands on the native entity\n")
clusters <- tibble(cache_key = "k", block_id = "b1", cluster_no = 1, canonical = "Odense University Hospital",
                   raw_sponsor = "Odense University Hospital (new string)", confidence = 1, reason = "[5/5]",
                   entity_type = "hospital", model_id = "q", prompt_version = "v3")
m <- registry_from_clusters(clusters, out$registry, out$assignments)
new_id <- live$entity_id[live$canonical == "Odense Universitetshospital"]
check("no new entity is minted", nrow(registry_live(m$registry)) == nrow(live))
check("the new string is assigned to the native entity",
      m$assignments$entity_id[m$assignments$raw_sponsor == "Odense University Hospital (new string)"] == new_id)

cat("\n"); if (fails) { cat(fails, "check(s) failed\n"); quit(status = 1L) }
cat("native names OK\n")
