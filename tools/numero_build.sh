#!/usr/bin/env bash
# Il numero di build di tutte le versioni dell'app: anno, giorno dell'anno, ore e minuti (UTC),
# es. 263581412 = 24 dicembre 2026 alle 14:12. Cresce sempre, anche tra due versioni uscite nella
# stessa ora, quindi un APK si installa sopra il precedente e l'app sa quando ce n'è uno nuovo.
# Resta sotto il massimo di Android (2100000000) fino al 2099. Si legge nelle Impostazioni.
exec date -u +%y%j%H%M
