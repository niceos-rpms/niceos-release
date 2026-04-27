#!/usr/bin/env bash
# niceos-detect-firmware.sh
# Автоопределение необходимых подпакетов linux-firmware для NiceOS
# Печатает ПОЛНЫЙ инвентарь оборудования, требования к прошивкам и предлагает установить нужные пакеты.
# Совместим с tdnf/dnf/microdnf. Опции ставятся перед подкомандой (важно для tdnf).

set -euo pipefail

#===========================#
#     ПАРАМЕТРЫ/ЦВЕТА       #
#===========================#

PKG_ROOT="linux-firmware"
FIRMWARE_DIR="/usr/lib/firmware"
LOG_FILE="/var/log/niceos-detect-firmware.log"

DRY_RUN=0
ASSUME_YES=0
SHOW_DEBUG=0
SHOW_ALL=0
HW_ONLY=0

if [ -t 1 ]; then
  C_RESET="$(tput sgr0 || true)"
  C_BOLD="$(tput bold || true)"
  C_DIM="$(tput dim || true)"
  C_RED="$(tput setaf 1 || true)"
  C_GREEN="$(tput setaf 2 || true)"
  C_YELLOW="$(tput setaf 3 || true)"
  C_BLUE="$(tput setaf 4 || true)"
  C_MAGENTA="$(tput setaf 5 || true)"
  C_CYAN="$(tput setaf 6 || true)"
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_MAGENTA=""; C_CYAN=""
fi

#===========================#
#        УТИЛИТЫ            #
#===========================#

usage() {
cat <<EOF
${C_BOLD}Автоопределение прошивок для установки (NiceOS)${C_RESET}

Использование: ${C_BOLD}$0${C_RESET} [опции]

Опции:
  --dry-run         Только показать, что было бы установлено, без установки
  -y, --yes         Не задавать вопросы, установить автоматически (если не --dry-run)
  -a, --all         Расширенный инвентарь (включая dmesg, подробные классы устройств)
  --hw-only         Показать только инвентарь оборудования и выйти
  -v, --verbose     Подробный лог и отладочная информация
  -h, --help        Эта справка

Лог: ${LOG_FILE}
EOF
}

need_bin() { command -v "$1" >/dev/null 2>&1; }

log() {
  echo -e "[$(date +'%F %T')] $*" >>"$LOG_FILE"
  [ "$SHOW_DEBUG" -eq 1 ] && echo -e "${C_DIM}$*${C_RESET}" 1>&2 || true
}

#===========================#
#   РАЗБОР АРГУМЕНТОВ       #
#===========================#

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    -y|--yes)  ASSUME_YES=1; shift ;;
    -a|--all)  SHOW_ALL=1; shift ;;
    --hw-only) HW_ONLY=1; shift ;;
    -v|--verbose) SHOW_DEBUG=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo -e "${C_RED}Неизвестная опция: $1${C_RESET}"; usage; exit 2 ;;
  esac
done

#===========================#
#    ПРОВЕРКА ОКРУЖЕНИЯ     #
#===========================#

for b in lspci lsusb uname modinfo awk sed grep sort uniq tr cut printf; do
  if ! need_bin "$b"; then
    echo -e "${C_YELLOW}Предупреждение:${C_RESET} утилита '${b}' не найдена (рекомендуется установить 'pciutils', 'usbutils', 'kmod')."
  fi
done

KERNEL="$(uname -r 2>/dev/null || echo "")"
CPU_VENDOR="$(awk -F: '/vendor_id/ {gsub(/^[ \t]+/,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null || echo "")"
CPU_MODEL="$(awk -F: '/model name/ {sub(/^[ \t]+/,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null || echo "")"

# Пакетный менеджер
PKG_MGR=""
if need_bin tdnf; then
  PKG_MGR="tdnf"
elif need_bin dnf; then
  PKG_MGR="dnf"
elif need_bin microdnf; then
  PKG_MGR="microdnf"
fi

pkg_is_installed() {
  if need_bin rpm; then
    rpm -q "$1" >/dev/null 2>&1
  else
    return 1
  fi
}

pkg_install() {
  local pkgs=("$@")

  if [ ${#pkgs[@]} -eq 0 ]; then
    echo -e "${C_YELLOW}Список пакетов пуст — нечего устанавливать.${C_RESET}"
    return 0
  fi

  if [ -z "$PKG_MGR" ]; then
    echo -e "${C_RED}Не найден пакетный менеджер (tdnf/dnf/microdnf).${C_RESET}"
    return 1
  fi

  local RUNNER=()
  if [ "$(id -u)" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
      RUNNER=(sudo)
    else
      echo -e "${C_YELLOW}Внимание:${C_RESET} запустите от root или установите sudo."
      return 1
    fi
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    echo -e "${C_BLUE}[dry-run]${C_RESET} ${PKG_MGR} -y install ${pkgs[*]}"
    return 0
  fi

  case "$PKG_MGR" in
    tdnf)
      echo -e "${C_DIM}>> ${RUNNER[*]} tdnf -y install ${pkgs[*]}${C_RESET}"
      "${RUNNER[@]}" tdnf -y install "${pkgs[@]}"
      ;;
    dnf)
      echo -e "${C_DIM}>> ${RUNNER[*]} dnf -y install ${pkgs[*]}${C_RESET}"
      "${RUNNER[@]}" dnf -y install "${pkgs[@]}"
      ;;
    microdnf)
      echo -e "${C_DIM}>> ${RUNNER[*]} microdnf -y install ${pkgs[*]}${C_RESET}"
      "${RUNNER[@]}" microdnf -y install "${pkgs[@]}"
      ;;
    *)
      echo -e "${C_RED}Неизвестный пакетный менеджер: ${PKG_MGR}${C_RESET}"
      return 1
      ;;
  esac
}

#===========================#
#   СБОР ИНВЕНТАРЯ HW       #
#===========================#

PCI_TXT="$(lspci -nnk 2>/dev/null || true)"
USB_TXT="$(lsusb 2>/dev/null || true)"
DMESG_TXT=""
if [ "$SHOW_ALL" -eq 1 ] && need_bin dmesg; then
  DMESG_TXT="$(dmesg -T 2>/dev/null || true)"
fi

# Сети (интерфейсы + драйвер/firmware, если доступен ethtool)
NET_TXT=""
if need_bin ip; then
  NET_TXT+="Interfaces (ip -br link):\n$(ip -br link 2>/dev/null || true)\n"
fi
if need_bin ethtool; then
  while IFS= read -r ifc; do
    ifc="${ifc%% *}"
    if [[ "$ifc" == lo || -z "$ifc" ]]; then continue; fi
    DRV="$(ethtool -i "$ifc" 2>/dev/null | awk -F': ' '/driver:/{print $2}')"
    FIR="$(ethtool -i "$ifc" 2>/dev/null | awk -F': ' '/firmware-version:/{print $2}')"
    NET_TXT+=$'\n'"$ifc  driver=${DRV:-?}  firmware=${FIR:-?}"
  done < <(ip -br link 2>/dev/null | awk '{print $1}')
fi

# Диски/контроллеры
LSBLK_TXT=""
if need_bin lsblk; then
  LSBLK_TXT="$(lsblk -d -o NAME,MODEL,VENDOR,SIZE,ROTA,TRAN 2>/dev/null || true)"
fi

# Загруженные модули
LSMOD_TXT=""
if need_bin lsmod; then
  LSMOD_TXT="$(lsmod 2>/dev/null || true)"
fi

#===========================#
#   ТРЕБОВАНИЯ ПРОШИВОК     #
#===========================#

declare -A FW_FILES=()   # файл прошивки -> 1
declare -A FW_DIRS=()    # топ-префикс -> 1
declare -A MOD_SEEN=()   # модуль -> 1

# 1) Модули «в работе» по lspci -nnk
while read -r line; do
  mod="$(echo "$line" | awk '/Kernel driver in use:/{print $5}')"
  [ -n "$mod" ] && MOD_SEEN["$mod"]=1
done < <(echo "$PCI_TXT")

# 2) Все загруженные модули
if [ -n "$LSMOD_TXT" ]; then
  while read -r m; do
    m="${m%% *}"
    [[ "$m" =~ ^Module|^$ ]] && continue
    MOD_SEEN["$m"]=1
  done < <(echo "$LSMOD_TXT" | awk 'NR>1{print $1}')
fi

# 3) Потенциальные модули по modalias (устройства, модули ещё не загружены)
if need_bin modprobe; then
  while IFS= read -r alias; do
    [ -z "$alias" ] && continue
    while read -r dep; do
      dep="${dep##*/}"; dep="${dep%.ko*}"
      [ -n "$dep" ] && MOD_SEEN["$dep"]=1
    done < <(modprobe --show-depends --quiet "$alias" 2>/dev/null | awk '{print $2}' || true)
  done < <(grep -h . /sys/bus/*/devices/*/modalias 2>/dev/null | sort -u)
fi

# Извлечь требования прошивок у всех найденных модулей
for m in "${!MOD_SEEN[@]}"; do
  if modinfo "$m" >/dev/null 2>&1; then
    while IFS= read -r fw; do
      [ -z "$fw" ] && continue
      FW_FILES["$fw"]=1
      # вычисление «топового» префикса
      top=""
      case "$fw" in
        */*) top="${fw%%/*}" ;;
        iwlwifi-*.ucode*) top="iwlwifi" ;;
        rtl_bt/*) top="rtl_bt" ;;
        rtw88/*) top="rtw88" ;;
        rtw89/*) top="rtw89" ;;
        rt*wifi/*) top="rtlwifi" ;;
        ipu3-*.bin|intel/ipu3-*.bin|intel/ipu3-fw*.bin) top="intel/ipu" ;;
        dsp_fw*|intel/dsp_fw*|intel/fw_sst*) top="intel" ;;
        *) top="$(echo "$fw" | sed -E 's/^([A-Za-z0-9_+.-]+).*/\1/')" ;;
      esac
      [ -n "$top" ] && FW_DIRS["$top"]=1
    done < <(modinfo -F firmware "$m" 2>/dev/null | tr ' ' '\n' | sort -u)
  fi
done

#===========================#
#    МАППИНГ -> ПАКЕТЫ      #
#===========================#

# Соответствие путей/префиксов прошивок подпакетам вашего SPEC:
declare -A MAP_DIR2PKG=(
  # GPU
  [amdgpu]="amd-gpu-firmware"
  [radeon]="amd-gpu-firmware"
  [i915]="intel-gpu-firmware"
  [nvidia]="nvidia-gpu-firmware"
  # microcode/amd
  [amd]="amd-ucode-firmware"
  [amdtee]="amd-ucode-firmware"
  ["amd-ucode"]="amd-ucode-firmware"
  # WiFi/BT Qualcomm-Atheros
  [ar3k]="atheros-firmware"
  [ath6k]="atheros-firmware"
  [ath9k_htc]="atheros-firmware"
  [ath10k]="atheros-firmware"
  [ath11k]="atheros-firmware"
  [ath12k]="atheros-firmware"
  [qca]="atheros-firmware"
  # Broadcom/Cypress FullMAC
  [brcm]="brcmfmac-firmware"
  [cypress]="brcmfmac-firmware"
  # Intel WiFi
  [iwlwifi]="iwlwifi-mvm-firmware"   # по умолчанию; ниже сузим
  # Realtek/Mediatek
  [rtl_bt]="realtek-firmware"
  [rtlwifi]="realtek-firmware"
  [rtw88]="realtek-firmware"
  [rtw89]="realtek-firmware"
  [mediatek]="mt7xxx-firmware"
  [mt76]="mt7xxx-firmware"
  # TI Wilink
  ["ti-connectivity"]="tiwilink-firmware"
  # NXP
  [nxp]="nxpwireless-firmware"
  # NET/Switch/NIC
  [liquidio]="liquidio-firmware"
  [mellanox]="mlxsw_spectrum-firmware"
  [mrvl]="mrvlprestera-firmware"
  [netronome]="netronome-firmware"
  [qed]="qed-firmware"
  # Qualcomm SoC / видео / BT
  [qcom]="qcom-firmware"
  [a300_p]="qcom-firmware"
  # Intel VSC/IPU
  [intel]="intel-audio-firmware"
  ["intel/ipu"]="intel-vsc-firmware"
  [vsc]="intel-vsc-firmware"
  # Cirrus
  [cirrus]="cirrus-audio-firmware"
  # DVB/мультимедиа
  [av7110]="dvb-firmware"
  [as102_data]="dvb-firmware"
  [cmmb]="dvb-firmware"
  [dvb]="dvb-firmware"
  [isdbt]="dvb-firmware"
  [lgs8g75]="dvb-firmware"
  [sms1xxx]="dvb-firmware"
  [tdmb]="dvb-firmware"
  [v4l-cx2]="dvb-firmware"
)

declare -A EXTRA_PKGS=()

# Эвристики по PCI/USB/CPU:
if echo "${CPU_VENDOR,,}" | grep -qi "amd"; then EXTRA_PKGS[amd-ucode-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'VGA compatible controller:.*(AMD|ATI)'; then EXTRA_PKGS[amd-gpu-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'VGA compatible controller:.*(NVIDIA)'; then EXTRA_PKGS[nvidia-gpu-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'VGA compatible controller:.*(Intel)'; then EXTRA_PKGS[intel-gpu-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'Audio device:.*Intel'; then EXTRA_PKGS[intel-audio-firmware]=1; fi
if (need_bin dmesg && dmesg 2>/dev/null | grep -qi 'cirrus') || echo "$USB_TXT" | grep -qi 'Cirrus'; then EXTRA_PKGS[cirrus-audio-firmware]=1; fi
if echo "$PCI_TXT" | grep -qi 'Mellanox'; then EXTRA_PKGS[mlxsw_spectrum-firmware]=1; fi
if echo "$PCI_TXT" | grep -qi 'Netronome'; then EXTRA_PKGS[netronome-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'QLogic|FastLinQ|Broadcom.*57(8|9)'; then EXTRA_PKGS[qed-firmware]=1; fi
if echo "$PCI_TXT" | grep -qi 'Cavium.*LiquidIO'; then EXTRA_PKGS[liquidio-firmware]=1; fi
if echo "$PCI_TXT" | grep -qi 'Marvell.*Prestera'; then EXTRA_PKGS[mrvlprestera-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'Qualcomm|Atheros'; then EXTRA_PKGS[atheros-firmware]=1; EXTRA_PKGS[qcom-firmware]=1; fi
if echo "$PCI_TXT" | grep -qi 'MediaTek'; then EXTRA_PKGS[mt7xxx-firmware]=1; fi
if echo "$PCI_TXT" | grep -qi 'Realtek' || echo "$USB_TXT" | grep -qi 'Realtek'; then EXTRA_PKGS[realtek-firmware]=1; fi
if echo "$PCI_TXT" | grep -qiE 'Intel.*(Imaging|IPU|Vision|VSC)'; then EXTRA_PKGS[intel-vsc-firmware]=1; fi

# Итоговый список пакетов
declare -A WANT_PKGS=()

# 1) По фактическим префиксам прошивок
for d in "${!FW_DIRS[@]}"; do
  pkg=""
  if [[ "$d" == "intel/ipu" ]]; then
    pkg="intel-vsc-firmware"
  else
    pkg="${MAP_DIR2PKG[$d]:-}"
  fi
  # спец-логика для iwlwifi: legacy/dvm/mvm
  if [[ "$d" == "iwlwifi" && -z "$pkg" ]]; then
    if echo "$PCI_TXT" | grep -qiE '3945|4965'; then
      pkg="iwlegacy-firmware"
    elif echo "$PCI_TXT" | grep -qiE 'iwl(100|105|135|1000|2000|2030|5000|5150|6000|6000g2a|6000g2b|6050)'; then
      pkg="iwlwifi-dvm-firmware"
    else
      pkg="iwlwifi-mvm-firmware"
    fi
  fi
  [ -n "${pkg:-}" ] && WANT_PKGS["$pkg"]=1 || log "Неизвестный префикс прошивки: '$d'"
done

# 2) Эвристики
for p in "${!EXTRA_PKGS[@]}"; do
  WANT_PKGS["$p"]=1
done

# 3) Всегда нужен whence
WANT_PKGS["${PKG_ROOT}-whence"]=1

#===========================#
#         ОТЧЁТ HW          #
#===========================#

echo -e "${C_BOLD}== Система ==${C_RESET}"
echo -e "  Ядро:         ${C_CYAN}${KERNEL}${C_RESET}"
echo -e "  CPU:          ${C_CYAN}${CPU_MODEL:-unknown}${C_RESET}"
echo -e "  CPU vendor:   ${C_CYAN}${CPU_VENDOR:-unknown}${C_RESET}"
echo

echo -e "${C_BOLD}== PCI устройства (lspci -nnk) ==${C_RESET}"
if [ -n "$PCI_TXT" ]; then
  echo -e "${PCI_TXT}" | sed 's/^/  /'
else
  echo -e "  ${C_YELLOW}<нет данных>${C_RESET}"
fi
echo

echo -e "${C_BOLD}== USB устройства (lsusb) ==${C_RESET}"
if [ -n "$USB_TXT" ]; then
  echo -e "${USB_TXT}" | sed 's/^/  /'
else
  echo -e "  ${C_YELLOW}<нет данных>${C_RESET}"
fi
echo

echo -e "${C_BOLD}== Сетевые интерфейсы ==${C_RESET}"
if [ -n "$NET_TXT" ]; then
  echo -e "$NET_TXT" | sed 's/^/  /'
else
  echo -e "  ${C_YELLOW}<нет данных>${C_RESET}"
fi
echo

echo -e "${C_BOLD}== Диски и носители ==${C_RESET}"
if [ -n "$LSBLK_TXT" ]; then
  echo -e "${LSBLK_TXT}" | sed 's/^/  /'
else
  echo -e "  ${C_YELLOW}<нет данных>${C_RESET}"
fi
echo

echo -e "${C_BOLD}== Загруженные модули (lsmod, top 40) ==${C_RESET}"
if [ -n "$LSMOD_TXT" ]; then
  echo -e "${LSMOD_TXT}" | awk 'NR==1 || NR<=41' | sed 's/^/  /'
else
  echo -e "  ${C_YELLOW}<нет данных>${C_RESET}"
fi
echo

if [ "$SHOW_ALL" -eq 1 ] && [ -n "$DMESG_TXT" ]; then
  echo -e "${C_BOLD}== dmesg (фильтр по firmware/ucode/iwl/ath/brcm/qcom/rtl) ==${C_RESET}"
  echo -e "${DMESG_TXT}" | grep -Ei 'firmware|ucode|iwl|ath|brcm|qcom|rtl|amd|amdgpu|i915' | sed 's/^/  /' || true
  echo
fi

#===========================#
#    ОТЧЁТ ПО ПРОШИВКАМ     #
#===========================#

echo -e "${C_BOLD}== Требуемые прошивки по модулям ядра ==${C_RESET}"
if [ "${#FW_FILES[@]}" -eq 0 ]; then
  echo -e "  ${C_YELLOW}modinfo не сообщил явных требований к прошивкам.${C_RESET}"
else
  for f in "${!FW_FILES[@]}"; do
    echo -e "  • ${C_CYAN}${f}${C_RESET}"
  done | sort
fi
echo

echo -e "${C_BOLD}== Сопоставленные префиксы прошивок -> подпакеты ==${C_RESET}"
if [ "${#FW_DIRS[@]}" -eq 0 ]; then
  echo -e "  ${C_YELLOW}<ничего не сопоставлено>${C_RESET}"
else
  for d in "${!FW_DIRS[@]}"; do
    printf "  • %-24s -> %s\n" "${C_MAGENTA}${d}${C_RESET}" "${MAP_DIR2PKG[$d]:-${C_YELLOW}<нет правила>${C_RESET}}"
  done | sort
fi
echo

echo -e "${C_BOLD}== Дополнительные пакеты по эвристике (CPU/PCI/USB/dmesg) ==${C_RESET}"
if [ "${#EXTRA_PKGS[@]}" -eq 0 ]; then
  echo -e "  <нет>"
else
  for p in "${!EXTRA_PKGS[@]}"; do
    echo -e "  • ${C_MAGENTA}${p}${C_RESET}"
  done | sort
fi
echo

echo -e "${C_BOLD}== Итоговые пакеты к установке ==${C_RESET}"
TO_INSTALL=()
for p in "${!WANT_PKGS[@]}"; do
  if pkg_is_installed "$p"; then
    echo -e "  ${C_DIM}• ${p} (уже установлен)${C_RESET}"
  else
    echo -e "  • ${C_GREEN}${p}${C_RESET}"
    TO_INSTALL+=("$p")
  fi
done | sort
echo

if [ "$HW_ONLY" -eq 1 ]; then
  echo -e "${C_BLUE}[hw-only]${C_RESET} Режим только-отчёт — установка пропущена."
  exit 0
fi

if [ "${#TO_INSTALL[@]}" -eq 0 ]; then
  echo -e "${C_GREEN}Все необходимые пакеты уже установлены.${C_RESET}"
  exit 0
fi

echo -e "Будут установлены: ${C_BOLD}${TO_INSTALL[*]}${C_RESET}"

if [ "$DRY_RUN" -eq 1 ]; then
  echo -e "${C_BLUE}[dry-run]${C_RESET} Установка пропущена."
  exit 0
fi

if [ "$ASSUME_YES" -eq 0 ]; then
  read -r -p "$(echo -e "${C_BOLD}Продолжить установку?${C_RESET} [y/N] ")" ans
  case "${ans,,}" in
    y|yes) ;;
    *) echo "Отмена."; exit 1 ;;
  esac
fi

pkg_install "${TO_INSTALL[@]}"
echo -e "${C_GREEN}Готово.${C_RESET} Установлены пакеты: ${TO_INSTALL[*]}"
