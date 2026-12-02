#!/usr/bin/env bash

# DNS-Check für DMARC, DKIM und SPF
# Benötigt: dig (apt install dnsutils)

N_DOMAIN=0
N_OK=0
N_ERROR=0
N_WARNING=0
N_SPF=0
N_DKIM=0
N_DMARC=0

# Standard-DKIM-Selector
DKIM_SELECTORS=("default" "selector1" "selector2" "google" "mail" "k1" "mail1-ispgateway")

DOMAINS=()

# Hilfe
usage() {
    echo "Verwendung:"
    echo "  $0 -f <domains.txt> [-d <selector>] [-D <selectors.txt>]"
    echo "  $0 <domain1> [domain2 ...] [-d <selector>] [-D <selectors.txt>]"
    echo
    echo "Optionen:"
    echo "  -f FILE    Domainliste aus Datei einlesen"
    echo "  -d NAME    Zusätzlichen DKIM-Selector hinzufügen"
    echo "  -D FILE    Weitere DKIM-Selector aus Datei einlesen"
    echo "  -h         Diese Hilfe anzeigen"
    exit 0
}

# DKIM-Selector hinzufügen (Duplikate vermeiden)
add_selector() {
    local selector="$1"

    for existing in "${DKIM_SELECTORS[@]}"; do
        [[ "$existing" == "$selector" ]] && return
    done

    DKIM_SELECTORS+=("$selector")
}

# Parameter auswerten
while [[ $# -gt 0 ]]; do
    case "$1" in

        -f|--file)
            [[ -n "$2" && -f "$2" ]] || {
                echo "Fehler: Domainliste fehlt oder nicht gefunden."
                exit 1
            }

            while IFS= read -r domain || [[ -n "$domain" ]]; do
                domain=$(echo "$domain" | tr -d '\r' | xargs)
                [[ -z "$domain" || "$domain" == \#* ]] && continue
                DOMAINS+=("$domain")
            done < "$2"

            shift 2
            ;;

        -d|--dkim)
			if [[ -z "$2" || "$2" == -* ]]; then
				echo "Fehler: DKIM-Selector fehlt oder ist ungültig."
				exit 1
			fi            

            add_selector "$2"
            shift 2
            ;;

        -D|--dkim-file)
            [[ -n "$2" && -f "$2" ]] || {
                echo "Fehler: Selector-Datei fehlt oder nicht gefunden."
                exit 1
            }

            while IFS= read -r selector || [[ -n "$selector" ]]; do
                selector=$(echo "$selector" | tr -d '\r' | xargs)
                [[ -z "$selector" || "$selector" == \#* ]] && continue
                add_selector "$selector"
            done < "$2"

            shift 2
            ;;

        -h|--help)
            usage
            ;;

        --)
            shift
            DOMAINS+=("$@")
            break
            ;;

        -*)
            echo "Fehler: Unbekannter Parameter: $1"
            usage
            ;;

        *)
            DOMAINS+=("$1")
            shift
            ;;
    esac
done

# Mindestens eine Domain erforderlich
if [[ ${#DOMAINS[@]} -eq 0 ]]; then
    echo "Fehler: Keine Domains angegeben."
    usage
fi


for domain in "${DOMAINS[@]}"; do
	
    # Leerzeilen und Kommentare überspringen
    domain=$(echo "$domain" | tr -d '\r' | xargs)
    [[ -z "$domain" || "$domain" == \#* ]] && continue

    echo
    echo "=========================================="
    echo "Domain: $domain"
    echo "=========================================="

    ((N_DOMAIN++))
    
    CURRENT_OK=1
    
    # SPF prüfen
    spf=$(dig +short TXT "$domain" | tr -d '"')
    spf_record=$(echo "$spf" | grep 'v=spf1')

    if [[ -n "$spf_record" ]]; then
        echo "[OK]    SPF:   $spf_record"
        ((N_SPF++))
    else
        echo "[FEHLER] SPF:   Kein SPF-Record gefunden"
        CURRENT_OK=0
    fi

    # DMARC prüfen
    dmarc=$(dig +short TXT "_dmarc.$domain" | tr -d '"')
    dmarc_record=$(echo "$dmarc" | grep 'v=DMARC1')

    if [[ -n "$dmarc_record" ]]; then
        echo "[OK]    DMARC: $dmarc_record"
        ((N_DMARC++))
    else
        echo "[FEHLER] DMARC: Kein DMARC-Record gefunden"
        CURRENT_OK=0
    fi

    # DKIM prüfen
    dkim_found=false

    for selector in "${DKIM_SELECTORS[@]}"; do
        dkim=$(dig +short TXT "${selector}._domainkey.$domain" | tr -d '"')

        if [[ "$dkim" == *"v=DKIM1"* || "$dkim" == *"p="* ]]; then
            echo "[OK]    DKIM:  Selector '$selector' gefunden"
            echo "        $dkim"
            dkim_found=true
            ((N_DKIM++))
        fi
    done

    if [[ "$dkim_found" == false ]]; then
        echo "[HINWEIS] DKIM: Kein Record mit bekannten Selectoren gefunden"
        ((N_WARNING++))   	
    fi
    
    if (( CURRENT_OK )); then
    	((N_OK++))
    else
    	((N_ERROR++))
    fi
    

done

echo
echo "DNS-Prüfung abgeschlossen."
echo 
echo "*** Zusammenfassung ***"
echo
echo "Domains geprüft:   ${N_DOMAIN}"
echo "davon OK:          ${N_OK}"
echo "davon mit Hinweis: ${N_WARNING}"
echo "davon mit Fehler:  ${N_ERROR}"
echo
echo "SPF-Einträge:      ${N_SPF}"
echo "DMARC-Einträge:    ${N_DMARC}"
echo "DKIM-Einträge:     ${N_DKIM}"
echo

