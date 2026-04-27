# %define _binary_filedigest_algorithm 15
# %define _source_filedigest_algorithm 15

Name:           niceos-release
Version:        5.2
Release:        1%{?dist}
Summary:        Contains files identifying the system as NiceOS
Summary(ru):    Содержит файлы, идентифицирующие систему как NiceOS

# RU: Специфическая корпоративная лицензия; оставлено как в исходнике.
# EN: Specific corporate license identifier; kept as in the original.
License:        ООО "НАЙС СОФТ ГРУПП"
URL:            https://niceos.ru/

Source0:        %{name}-%{version}.tar.gz
Source1:        lsb_release
Source2:        EULA_RU
Source3:        niceos-detect-firmware.sh

Packager:       NICE SOFT GROUP LLC (ООО "НАЙС СОФТ ГРУПП") 5024245440 <niceos@ncsgp.ru>
Vendor:         NiceSOFT
Distribution:   NiceOS.Core
BugURL:         https://bugs.niceos.ru/
VCS:            https://specs.niceos.ru/rmps/%{name}

Provides:       system-release
Provides:       system-release(%{version})
Provides:       system-release(releasever) = %{version}

Requires:       bash

BuildArch:      noarch

%description
niceos-release provides the files used to identify an installation as NiceOS,
including release and version information and related system identification
metadata used by various tools.

%description -l ru
niceos-release содержит файлы, необходимые для идентификации установленной
системы как NiceOS. Пакет включает сведения о версии/релизе и метаданные
идентификации, используемые различными утилитами.


%install
rm -rf %{buildroot}

install -d %{buildroot}%{_sysconfdir}
install -d %{buildroot}%{_libdir}
install -d %{buildroot}%{_bindir}

# RU: Установка lsb_release и EULA.
# EN: Install lsb_release and EULA.
install -m 0755 %{SOURCE1} %{buildroot}%{_bindir}/lsb_release
install -m 0644 %{SOURCE2} %{buildroot}%{_sysconfdir}/EULA_RU

# RU: Скрипт обнаружения прошивки/платформы.
# EN: Firmware/platform detection script.
install -m 0755 %{SOURCE3} %{buildroot}%{_bindir}/niceos-detect-firmware.sh

# RU: /etc/niceos-release (содержимое как в исходнике, с улучшенной читаемостью).
# EN: /etc/niceos-release (same content as original, formatted for readability).
cat > %{buildroot}%{_sysconfdir}/niceos-release << "EOF"
# Реквизиты компании:
# ООО "НАЙС СОФТ ГРУПП" 5024245440 <niceos@ncsgp.ru>
#
# Этот файл содержит основную информацию о версии и сборке операционной системы NiceOS.
# Используется для идентификации системы и предоставления метаданных для различных утилит и скриптов.
#
# Название и версия операционной системы
NiceOS %{version}
#
# Номер сборки для отслеживания конкретного релиза
NICEOS_BUILD_NUMBER=%{release}
#
# Дата сборки (обновляется при каждой сборке)
BUILD_DATE=$(date)
#
# Архитектура системы для проверки совместимости
ARCHITECTURE=x86_64
#
# Ссылка на официальный сайт
WEBSITE=https://niceos.ru/
#
# Контактная информация для технической поддержки
SUPPORT_EMAIL=support@niceos.ru
#
# Лицензия, под которой распространяется система
LICENSE=ООО "НАЙС СОФТ ГРУПП" 5024245440
EOF

# RU: /etc/lsb-release.
# EN: /etc/lsb-release.
cat > %{buildroot}%{_sysconfdir}/lsb-release << "EOF"
# Реквизиты компании:
# ООО "НАЙС СОФТ ГРУПП" 5024245440 <niceos@ncsgp.ru>
#
# Этот файл предоставляет информацию о дистрибутиве в формате Linux Standard Base (LSB).
# Используется утилитой lsb_release и другими инструментами для идентификации системы.
DISTRIB_ID="NiceOS"
DISTRIB_RELEASE="%{version}"
DISTRIB_CODENAME="GOST"
DISTRIB_DESCRIPTION="NiceOS %{version}"
EOF

# RU: /usr/lib/os-release.
# EN: /usr/lib/os-release.
# RU: Переменная version_id вычислялась, но не использовалась; оставляем только то, что влияет на результат.
# EN: The version_id variable was computed but unused; keep only what affects the resulting file.
cat > %{buildroot}%{_libdir}/os-release << "EOF"
# Реквизиты компании:
# ООО "НАЙС СОФТ ГРУПП" 5024245440 <niceos@ncsgp.ru>
#
# Этот файл предоставляет информацию о системе в формате, совместимом с systemd и другими современными инструментами.
# Используется для идентификации операционной системы и её версии.
NAME="NiceOS"
VERSION="%{version}"
ID="niceos"
ID_LIKE="rhel centos fedora"
VERSION_ID="%{version}"
PRETTY_NAME="NiceSOFT NiceOS Linux RU %{version}"
ANSI_COLOR="1;32"
HOME_URL="https://niceos.ru/"
BUG_REPORT_URL="https://bugs.niceos.ru/"
SUPPORT_URL="https://support.niceos.ru/"
DOCUMENTATION_URL="https://docs.niceos.ru/"
LOGO="niceos-logo"
CPE_NAME="cpe:/o:niceos:niceos:5::baseos"
EDITION="cloud"
EOF

# RU: Симлинк /etc/os-release -> /usr/lib/os-release.
# EN: Symlink /etc/os-release -> /usr/lib/os-release.
ln -sv %{_libdir}/os-release %{buildroot}%{_sysconfdir}/os-release

# RU: /etc/issue.
# EN: /etc/issue.
cat > %{buildroot}%{_sysconfdir}/issue << "EOF"
Добро пожаловать в \s \v (\m) - Ядро \r (\l) \n
EOF

# RU: /etc/issue.net.
# EN: /etc/issue.net.
cat > %{buildroot}%{_sysconfdir}/issue.net << "EOF"
Добро пожаловать в NiceOS \v (%m) - Ядро %r (%t)
EOF

%post

%files
%{_bindir}/lsb_release
%{_bindir}/niceos-detect-firmware.sh
%config(noreplace) %{_sysconfdir}/EULA_RU
%config(noreplace) %{_sysconfdir}/niceos-release
%config(noreplace) %{_sysconfdir}/lsb-release
%config(noreplace) %{_libdir}/os-release
%config(noreplace) %{_sysconfdir}/os-release
%config(noreplace) %{_sysconfdir}/issue
%config(noreplace) %{_sysconfdir}/issue.net

%changelog
* Fri Jan 09 2026 NiceOS Team <niceos@ncsgp.ru> - 5.2-1
- Initial build for NiceOS (Первая сборка для НАЙС.ОС)
