# module.sh — módulo flatpak do slackdep
#
# Apps do Flathub pelo flatpak do sistema (/var/lib/flatpak).
# Comando: slackdep flatpak search|info|install|remove|update|list|apply
#
# Este arquivo só define funções. Ele é carregado pelo slackdep (núcleo) e
# usa as funções do núcleo: die, info, warn, need_root, take_lock,
# dry_run_end, as cores c_* e as variáveis DRY_RUN, CONF e LOGDIR.
#
# O slackdep não resolve dependências de apps flatpak: o próprio flatpak
# instala os runtimes. O módulo só repassa os comandos para o flatpak do
# sistema, garante o remote flathub, simula com -dry_run=on e registra cada
# ação em $LOGDIR/flatpak.log.
#
# apply instala os apps listados em $CONF/flatpak.list (um ID por linha;
# "#" começa comentário), para reproduzir a configuração em outra máquina.
#
# Copyright (C) 2026 Antonio Henrique
# GPL versão 2 ou posterior.

FLATPAK_REMOTE=flathub
FLATPAK_URL=https://dl.flathub.org/repo/flathub.flatpakrepo

flatpak_need() {
	command -v flatpak >/dev/null 2>&1 ||
		die "O flatpak não está instalado. Instale pelo SlackBuild: slackdep install flatpak"
}

# Verdadeiro se o app está instalado no sistema
flatpak_installed() {
	flatpak info --system "$1" >/dev/null 2>&1
}

# Versão e download do app no remote, em inglês para o sed
flatpak_summary() {
	LC_ALL=C flatpak remote-info "$FLATPAK_REMOTE" "$1" 2>/dev/null |
		sed -n 's/^ *\(Version\|Download\): */\1 /p' | paste -sd' ' -
}

# Pesquisa e detalhes precisam do remote. Sem ele: como root, adiciona e
# atualiza o catálogo; sem root, avisa como resolver.
flatpak_remote_ready() {
	flatpak remotes --system --columns=name 2>/dev/null | grep -qx "$FLATPAK_REMOTE" && return 0
	if [ "$(id -u)" != 0 ] || [ "$DRY_RUN" = on ]; then
		die "O remote $FLATPAK_REMOTE não está configurado. Rode este comando como root para adicioná-lo, ou: flatpak remote-add --system --if-not-exists $FLATPAK_REMOTE $FLATPAK_URL"
	fi
	flatpak_remote
	info "Atualizando o catálogo do $FLATPAK_REMOTE"
	flatpak update --system --appstream -y "$FLATPAK_REMOTE" ||
		warn "Não foi possível atualizar o catálogo; a busca pode não encontrar apps."
}

flatpak_log() {
	mkdir -p "$LOGDIR" 2>/dev/null
	printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOGDIR/flatpak.log"
}

# Garante o remote flathub no sistema (na simulação só avisa)
flatpak_remote() {
	flatpak remotes --system --columns=name 2>/dev/null | grep -qx "$FLATPAK_REMOTE" && return 0
	if [ "$DRY_RUN" = on ]; then
		warn "O remote $FLATPAK_REMOTE não está configurado; seria adicionado."
		return 0
	fi
	info "Adicionando o remote $FLATPAK_REMOTE ao sistema"
	flatpak remote-add --system --if-not-exists "$FLATPAK_REMOTE" "$FLATPAK_URL" ||
		die "Não foi possível adicionar o remote $FLATPAK_REMOTE."
}

# Ações que alteram o sistema: root e trava (a simulação dispensa os dois)
flatpak_prepare() {
	[ "$DRY_RUN" = on ] && return 0
	need_root
	take_lock
}

# Mostra os resultados do flatpak search, um app por bloco: nome e versão,
# ID e descrição; o nome sai em ciano (c_cyn, vazio se não houver cor). Cada linha cabe na largura do terminal (cut); IDs longos
# não empurram a descrição para fora da tela.
flatpak_table() {
	awk -F'\t' -v on="$c_cyn" -v off="$c_off" 'NF >= 3 {
		if ($4 != "") print on $1 off "  " $4; else print on $1 off
		print "    " $3
		if ($2 != "") print "    " $2
		print ""
	}' | cut -c1-100
}

# Catálogo (appstream) do remote: o flatpak não o atualiza sozinho. Se estiver
# mais velho que FLATPAK_CATALOG_MAX_AGE (segundos, padrão 1 dia): como root,
# atualiza; sem root, avisa como atualizar. Sem catálogo, não diz nada.
flatpak_catalog_check() {
	local dir="${FLATPAK_APPSTREAM_DIR:-/var/lib/flatpak/appstream}"
	local act="$dir/$FLATPAK_REMOTE/$(uname -m)/active" ts age max="${FLATPAK_CATALOG_MAX_AGE:-86400}"
	ts=$(stat -L -c %Y "$act" 2>/dev/null) || return 0
	age=$(( $(date +%s) - ts ))
	[ "$age" -le "$max" ] && return 0
	if [ "$(id -u)" = 0 ] && [ "$DRY_RUN" != on ]; then
		info "Catálogo do $FLATPAK_REMOTE com $((age / 86400)) dia(s): atualizando"
		flatpak update --system --appstream -y "$FLATPAK_REMOTE" ||
			warn "Não foi possível atualizar o catálogo; a busca pode estar desatualizada."
	else
		warn "Catálogo do $FLATPAK_REMOTE com $((age / 3600)) hora(s). Para atualizar, rode como root: flatpak update --appstream -y $FLATPAK_REMOTE"
	fi
}

# Pesquisa no Flathub. Padrão: só nome e ID do app (o flatpak também casaria
# com a descrição, o que traz muitos resultados sem relação). --all inclui a
# descrição.
flatpak_search() {
	local all=off a out term=() lower n
	for a in "$@"; do
		case "$a" in
			--all) all=on ;;
			*) term+=("$a") ;;
		esac
	done
	[ ${#term[@]} -ge 1 ] || die "Uso: slackdep flatpak search TERMO [--all]"
	flatpak_remote_ready
	flatpak_catalog_check
	out=$(flatpak search "${term[@]}")
	if [ "$all" = on ]; then
		if [ -n "$out" ]; then printf '%s\n' "$out" | flatpak_table; else echo "Nenhum app encontrado."; fi
		return 0
	fi
	lower=$(printf '%s' "${term[*]}" | tr '[:upper:]' '[:lower:]')
	out=$(printf '%s\n' "$out" | awk -F'\t' -v t="$lower" '
		NF >= 3 {
			nome = tolower($1); id = tolower($3)
			if (index(nome, t) || index(id, t)) print
		}')
	n=$(printf '%s' "$out" | grep -c .)
	if [ "$n" -eq 0 ]; then
		echo "Nenhum app encontrado pelo nome ou ID. Use --all para procurar também na descrição."
		return 0
	fi
	printf '%s\n' "$out" | flatpak_table
	echo "$n app(s) encontrado(s) pelo nome ou ID. Use --all para procurar também na descrição."
}

# Menu: copia os .desktop exportados pelo flatpak para a pasta do usuário.
# O KDE não lista os links de /var/lib/flatpak/exports (verificado), mas lista
# os arquivos copiados em ~/.local/share/applications. Roda como o usuário:
# a pasta é dele, e root não deve gravar nela.
flatpak_menu() {
	[ "$(id -u)" != 0 ] || die "O menu é do usuário: rode 'slackdep flatpak menu' sem root."
	local dest="$HOME/.local/share/applications"
	local exp src f id out b n=0 removed=0
	local -a keep=()
	mkdir -p "$dest" || die "Não consegui criar $dest"
	for src in "${FLATPAK_EXPORTS:-/var/lib/flatpak/exports/share/applications}" \
		"$HOME/.local/share/flatpak/exports/share/applications"; do
		[ -d "$src" ] || continue
		for f in "$src"/*.desktop; do
			[ -e "$f" ] || continue
			id=${f##*/}; id=${id%.desktop}
			out="$dest/flatpak-$id.desktop"
			keep+=("flatpak-$id.desktop")
			# cat segue o link: a cópia tem o conteúdo, não o link
			if ! cmp -s "$f" "$out"; then
				cat "$f" > "$out" || die "Não consegui gravar $out"
				n=$((n + 1))
			fi
		done
	done
	for f in "$dest"/flatpak-*.desktop; do
		[ -e "$f" ] || continue
		b=${f##*/}
		printf '%s\n' "${keep[@]}" | grep -qx "$b" && continue
		rm -f "$f" && removed=$((removed + 1))
	done
	info "Menu: ${n} atualizado(s), ${removed} removido(s) em $dest"
	if [[ "$XDG_CURRENT_DESKTOP" == *KDE* ]] && command -v kbuildsycoca6 >/dev/null; then
		kbuildsycoca6 --noincremental >/dev/null 2>&1 && info "Cache do KDE reconstruído."
	fi
	echo "Em outros ambientes, saia e entre de novo para ver a lista atualizada."
}

# Ponto de entrada do módulo: slackdep flatpak SUBCOMANDO [ARGS]
module_flatpak_run() {
	local sub=${1:-} app line lista out
	local apps=() todo=() ok=()
	[ $# -gt 0 ] && shift
	flatpak_need

	case "$sub" in
		search)
			flatpak_search "$@"
			;;

		info)
			[ $# -ge 1 ] || die "Uso: slackdep flatpak info APP"
			flatpak_remote_ready
			flatpak_catalog_check
			LC_ALL=C flatpak remote-info "$FLATPAK_REMOTE" "$1" 2>/dev/null ||
				die "App não encontrado no remote $FLATPAK_REMOTE: $1"
			;;

		install)
			[ $# -ge 1 ] || die "Uso: slackdep flatpak install APP..."
			flatpak_prepare
			flatpak_remote
			for app in "$@"; do
				if flatpak_installed "$app"; then
					printf '  [%s%-10s%s] %s  %s\n' "$c_grn" "instalado" "$c_off" "$app" "${c_gry}(já no sistema)${c_off}"
				else
					todo+=("$app")
					printf '  [%s%-10s%s] %s  %s\n' "$c_blu" "instalar" "$c_off" "$app" "${c_gry}$(flatpak_summary "$app")${c_off}"
				fi
			done
			if [ ${#todo[@]} -eq 0 ]; then
				echo "nada a fazer."
				return 0
			fi
			if [ "$DRY_RUN" = on ]; then
				dry_run_end
				return 0
			fi
			info "Instalando no sistema: ${todo[*]}"
			flatpak install --system -y "$FLATPAK_REMOTE" "${todo[@]}" ||
				{ flatpak_log "FALHOU install ${todo[*]}"; die "flatpak install falhou."; }
			flatpak_log "install ${todo[*]}"
			echo "Para o app aparecer no menu, rode como seu usuário: slackdep flatpak menu"
			;;

		remove)
			[ $# -ge 1 ] || die "Uso: slackdep flatpak remove APP..."
			flatpak_prepare
			for app in "$@"; do
				if flatpak_installed "$app"; then
					ok+=("$app")
					printf '  [%s%-10s%s] %s\n' "$c_red" "remover" "$c_off" "$app"
				else
					printf '  [%s%-10s%s] %s  %s\n' "$c_gry" "ausente" "$c_off" "$app" "(não instalado no sistema)"
				fi
			done
			if [ ${#ok[@]} -eq 0 ]; then
				echo "nada a fazer."
				return 0
			fi
			if [ "$DRY_RUN" = on ]; then
				dry_run_end
				return 0
			fi
			info "Removendo do sistema: ${ok[*]}"
			flatpak uninstall --system -y "${ok[@]}" ||
				{ flatpak_log "FALHOU remove ${ok[*]}"; die "flatpak uninstall falhou."; }
			flatpak_log "remove ${ok[*]}"
			echo "Para atualizar o menu, rode como seu usuário: slackdep flatpak menu"
			;;

		update)
			flatpak_prepare
			if [ "$DRY_RUN" = on ]; then
				out=$(flatpak remote-ls --updates --system 2>/dev/null)
				if [ -n "$out" ]; then
					echo "Atualizações pendentes:"
					echo "$out"
				else
					echo "Nenhuma atualização pendente."
				fi
				dry_run_end
				return 0
			fi
			info "Atualizando apps flatpak do sistema"
			flatpak update --system -y "$@" ||
				{ flatpak_log "FALHOU update $*"; die "flatpak update falhou."; }
			flatpak_log "update ${*:-todos}"
			echo "Para atualizar o menu, rode como seu usuário: slackdep flatpak menu"
			;;

		menu)
			flatpak_menu
			;;

		list)
			out=$(flatpak list --app --system --columns=application,version,branch,origin)
			if [ -n "$out" ]; then
				echo "$out"
			else
				echo "Nenhum app instalado no sistema. Para instalar: slackdep flatpak install APP"
			fi
			;;

		apply)
			lista=${FLATPAK_LIST:-$CONF/flatpak.list}
			[ -r "$lista" ] || die "Lista não encontrada: $lista (um ID de app por linha; # comenta)."
			while read -r line; do
				line=${line%%#*}
				line=${line//[[:space:]]/}
				[ -n "$line" ] && apps+=("$line")
			done < "$lista"
			if [ ${#apps[@]} -eq 0 ]; then
				echo "A lista não tem apps."
				return 0
			fi
			module_flatpak_run install "${apps[@]}"
			;;

		*)
			die "Uso: slackdep flatpak search|info|install|remove|update|list|apply|menu (veja: slackdep help)"
			;;
	esac
}
