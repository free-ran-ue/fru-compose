#!/bin/bash

########################################################
# Script for integration test
#
# Usage:
#   ./integration-test.sh [basic | dc-static | dc-dynamic | ulcl | xnhandover | n2handover]
#
# Description:
#   This script is used to test the functionality of free-ran-ue.
########################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DOCKER_PATH='../../'
BASIC_COMPOSE_FILE="${SCRIPT_DIR}/${DOCKER_PATH}/docker-compose.yaml"
DC_STATIC_COMPOSE_FILE="${SCRIPT_DIR}/${DOCKER_PATH}/docker-compose-dc-static.yaml"
DC_DYNAMIC_COMPOSE_FILE="${SCRIPT_DIR}/${DOCKER_PATH}/docker-compose-dc-dynamic.yaml"
ULCL_COMPOSE_FILE="${SCRIPT_DIR}/${DOCKER_PATH}/docker-compose-ulcl.yaml"
HO_COMPOSE_FILE="${SCRIPT_DIR}/${DOCKER_PATH}/docker-compose-ho.yaml"

FREE5GC_CONSOLE_BASE_URL='http://127.0.0.1:5000'

FREE5GC_CONSOLE_LOGIN_DATA_FILE="${SCRIPT_DIR}/free5gc-console-login-data.json"
FREE5GC_CONSOLE_SUBSCRIBER_DATA_FILE="${SCRIPT_DIR}/free5gc-console-subscriber-data.json"

FRU_CONSOLE_BASE_URL='http://127.0.0.1:40104'

FRU_CONSOLE_LOGIN_DATA_FILE="${SCRIPT_DIR}/fru-console-login-data.json"
FRU_CONSOLE_UE_DC_ON_DATA_FILE="${SCRIPT_DIR}/fru-console-ue-dc-on-data.json"
FRU_CONSOLE_UE_DC_OFF_DATA_FILE="${SCRIPT_DIR}/fru-console-ue-dc-off-data.json"
FRU_CONSOLE_UE_XN_HANDOVER_DATA_FILE="${SCRIPT_DIR}/fru-console-ue-xn-handover-data.json"
FRU_CONSOLE_UE_XN_HANDOVER_BACK_DATA_FILE="${SCRIPT_DIR}/fru-console-ue-xn-handover-back-data.json"
FRU_CONSOLE_UE_N2_HANDOVER_DATA_FILE="${SCRIPT_DIR}/fru-console-ue-n2-handover-data.json"
FRU_CONSOLE_UE_N2_HANDOVER_BACK_DATA_FILE="${SCRIPT_DIR}/fru-console-ue-n2-handover-back-data.json"

FRU_CONSOLE_UE_XN_HANDOVER_API='/api/console/gnb/ue/handover/target'
FRU_CONSOLE_UE_N2_HANDOVER_API='/api/console/gnb/ue/handover/n2'

TEST_POOL="basic|dc-static|dc-dynamic|ulcl|xnhandover|n2handover"

Usage() {
    echo "Usage: $0 [basic | dc-static | dc-dynamic | ulcl | xnhandover | n2handover]"
    exit 1
}

start_docker_compose() {
    if ! docker compose -f $1 up -d --wait --wait-timeout 180; then
        echo "Failed to start docker compose!"
        return 1
    fi
    sleep 2

    docker ps -a
    return 0
}

stop_docker_compose() {
    if ! docker compose -f $1 down; then
        echo "Failed to stop docker compose!"
        return 1
    fi

    return 0
}

free5gc_console_login() {
    local token=$(curl -s -X POST $FREE5GC_CONSOLE_BASE_URL/api/login -H "Content-Type: application/json" -d @$FREE5GC_CONSOLE_LOGIN_DATA_FILE | jq -r '.access_token')
    if [ -z "$token" ] || [ "$token" = "null" ]; then
        echo "Failed to get token!"
        return 1
    fi

    echo "$token"
    return 0
}

free5gc_console_subscriber_action() {
    local token=$(free5gc_console_login)
    if [ -z "$token" ]; then
        echo "Failed to get token!"
        return 1
    fi

    local imsi=$(jq -r '.ueId' "$FREE5GC_CONSOLE_SUBSCRIBER_DATA_FILE" | sed 's/imsi-//')
    local plmn_id=$(jq -r '.plmnID' "$FREE5GC_CONSOLE_SUBSCRIBER_DATA_FILE")

    case $1 in
        "post")
            if curl -s --fail -X POST $FREE5GC_CONSOLE_BASE_URL/api/subscriber/imsi-$imsi/$plmn_id -H "Content-Type: application/json" -H "Token: $token" -d @$FREE5GC_CONSOLE_SUBSCRIBER_DATA_FILE; then
                echo "Subscriber created successfully!"
                return 0
            else
                echo "Failed to create subscriber!"
                return 1
            fi
        ;;
        "delete")
            if curl -s --fail -X DELETE $FREE5GC_CONSOLE_BASE_URL/api/subscriber/imsi-$imsi/$plmn_id -H "Content-Type: application/json" -H "Token: $token" -d @$FREE5GC_CONSOLE_SUBSCRIBER_DATA_FILE; then
                echo "Subscriber deleted successfully!"
                return 0
            else
                echo "Failed to delete subscriber!"
                return 1
            fi
        ;;
    esac
}

fru_console_login() {
    local token=$(curl -s -X POST $FRU_CONSOLE_BASE_URL/api/console/login -H "Content-Type: application/json" -d @$FRU_CONSOLE_LOGIN_DATA_FILE | jq -r '.token')
    if [ -z "$token" ] || [ "$token" = "null" ]; then
        echo "Failed to get token!"
        return 1
    fi

    echo "$token"
    return 0
}

# fru_console_ue_dc_switch <api path> <data file>
#   DC on:  /api/console/gnb/ue/nrdc/target, with the secondary gNB's Xn address in the data file
#   DC off: /api/console/gnb/ue/nrdc, the master gNB releases the secondary gNB bound to the UE
fru_console_ue_dc_switch() {
    local token=$(fru_console_login)
    if [ -z "$token" ]; then
        echo "Failed to get token!"
        return 1
    fi

    if curl -s --fail -X POST $FRU_CONSOLE_BASE_URL$1 -H "Content-Type: application/json" -H "Authorization: $token" -d @$2; then
        echo "UE DC switch successful!"
        return 0
    else
        echo "Failed to switch UE DC!"
        return 1
    fi
}

# fru_console_ue_handover <api path> <data file>
#   Xn: /api/console/gnb/ue/handover/target, with the target gNB's Xn address in the data file
#   N2: /api/console/gnb/ue/handover/n2, with the target gNB's ID and TAC in the data file
fru_console_ue_handover() {
    local token=$(fru_console_login)
    if [ -z "$token" ]; then
        echo "Failed to get token!"
        return 1
    fi

    if curl -s --fail -X POST $FRU_CONSOLE_BASE_URL$1 -H "Content-Type: application/json" -H "Authorization: $token" -d @$2; then
        echo "UE handover successful!"
        return 0
    else
        echo "Failed to handover UE!"
        return 1
    fi
}

# run_handover_test <api path> <data file> <back data file>
#   Hands the UE over from gNB 1 to gNB 2 and back, checking the data plane after each handover.
run_handover_test() {
    if ! start_docker_compose $HO_COMPOSE_FILE; then
        echo "Failed to start docker compose!"
        exit 1
    fi

    if ! free5gc_console_subscriber_action "post"; then
        echo "Failed to create subscriber!"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    docker exec -d ue ./free-ran-ue ue -c uecfg.yaml

    sleep 3

    if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
        echo "Failed to ping 1.1.1.1!"
        free5gc_console_subscriber_action "delete"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    if ! fru_console_ue_handover $1 $2; then
        echo "Failed to handover UE!"
        free5gc_console_subscriber_action "delete"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    sleep 3

    if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
        echo "Failed to ping 1.1.1.1!"
        free5gc_console_subscriber_action "delete"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    if ! fru_console_ue_handover $1 $3; then
        echo "Failed to handover UE back!"
        free5gc_console_subscriber_action "delete"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    sleep 3

    if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
        echo "Failed to ping 1.1.1.1!"
        free5gc_console_subscriber_action "delete"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    if ! free5gc_console_subscriber_action "delete"; then
        echo "Failed to delete subscriber!"
        stop_docker_compose $HO_COMPOSE_FILE
        exit 1
    fi

    if ! stop_docker_compose $HO_COMPOSE_FILE; then
        echo "Failed to stop docker compose!"
        exit 1
    fi
}

main() {
    if [[ ! "$TEST_POOL" =~ "$1" ]]; then
        echo "Invalid test type: $1"
        Usage
        exit 1
    fi

    case $1 in
        "basic")
            if ! start_docker_compose $BASIC_COMPOSE_FILE; then
                echo "Failed to start docker compose!"
                exit 1
            fi

            if ! free5gc_console_subscriber_action "post"; then
                echo "Failed to create subscriber!"
                stop_docker_compose $BASIC_COMPOSE_FILE
                exit 1
            fi

            docker exec -d ue ./free-ran-ue ue -c uecfg.yaml

            sleep 3

            if ! docker exec ue ping -I ueTun0 8.8.8.8 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $BASIC_COMPOSE_FILE
                exit 1
            fi

            if ! free5gc_console_subscriber_action "delete"; then
                echo "Failed to delete subscriber!"
                stop_docker_compose $BASIC_COMPOSE_FILE
                exit 1
            fi

            if ! stop_docker_compose $BASIC_COMPOSE_FILE; then
                echo "Failed to stop docker compose!"
                exit 1
            fi
        ;;
        "dc-static")
            if ! start_docker_compose $DC_STATIC_COMPOSE_FILE; then
                echo "Failed to start docker compose!"
                exit 1
            fi

            if ! free5gc_console_subscriber_action "post"; then
                echo "Failed to create subscriber!"
                stop_docker_compose $DC_STATIC_COMPOSE_FILE
                exit 1
            fi

            docker exec -d ue ./free-ran-ue ue -c uecfg.yaml

            sleep 3

            if ! docker exec ue ping -I ueTun0 8.8.8.8 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_STATIC_COMPOSE_FILE
                exit 1
            fi

            if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_STATIC_COMPOSE_FILE
                exit 1
            fi

            if ! free5gc_console_subscriber_action "delete"; then
                echo "Failed to delete subscriber!"
                stop_docker_compose $DC_STATIC_COMPOSE_FILE
                exit 1
            fi

            if ! stop_docker_compose $DC_STATIC_COMPOSE_FILE; then
                echo "Failed to stop docker compose!"
                exit 1
            fi
        ;;
        "dc-dynamic")
            if ! start_docker_compose $DC_DYNAMIC_COMPOSE_FILE; then
                echo "Failed to start docker compose!"
                exit 1
            fi

            if ! free5gc_console_subscriber_action "post"; then
                echo "Failed to create subscriber!"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            docker exec -d ue ./free-ran-ue ue -c uecfg.yaml

            sleep 3

            if ! docker exec ue ping -I ueTun0 8.8.8.8 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
                echo "Failed to ping 1.1.1.1!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! fru_console_ue_dc_switch /api/console/gnb/ue/nrdc/target $FRU_CONSOLE_UE_DC_ON_DATA_FILE; then
                echo "Failed to switch UE DC!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            sleep 3

            if ! docker exec ue ping -I ueTun0 8.8.8.8 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
                echo "Failed to ping 1.1.1.1!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! fru_console_ue_dc_switch /api/console/gnb/ue/nrdc $FRU_CONSOLE_UE_DC_OFF_DATA_FILE; then
                echo "Failed to switch UE DC!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            sleep 3

            if ! docker exec ue ping -I ueTun0 8.8.8.8 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
                echo "Failed to ping 1.1.1.1!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! free5gc_console_subscriber_action "delete"; then
                echo "Failed to delete subscriber!"
                stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE
                exit 1
            fi

            if ! stop_docker_compose $DC_DYNAMIC_COMPOSE_FILE; then
                echo "Failed to stop docker compose!"
                exit 1
            fi
        ;;
        "ulcl")
            if ! start_docker_compose $ULCL_COMPOSE_FILE; then
                echo "Failed to start docker compose!"
                exit 1
            fi

            if ! free5gc_console_subscriber_action "post"; then
                echo "Failed to create subscriber!"
                stop_docker_compose $ULCL_COMPOSE_FILE
                exit 1
            fi

            docker exec -d ue ./free-ran-ue ue -c uecfg.yaml

            sleep 3

            if ! docker exec ue ping -I ueTun0 8.8.8.8 -c 5; then
                echo "Failed to ping 8.8.8.8!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $ULCL_COMPOSE_FILE
                exit 1
            fi

            if ! docker exec ue ping -I ueTun0 1.1.1.1 -c 5; then
                echo "Failed to ping 1.1.1.1!"
                free5gc_console_subscriber_action "delete"
                stop_docker_compose $ULCL_COMPOSE_FILE
                exit 1
            fi

            if ! free5gc_console_subscriber_action "delete"; then
                echo "Failed to delete subscriber!"
                stop_docker_compose $ULCL_COMPOSE_FILE
                exit 1
            fi

            if ! stop_docker_compose $ULCL_COMPOSE_FILE; then
                echo "Failed to stop docker compose!"
                exit 1
            fi
        ;;
        "xnhandover")
            run_handover_test $FRU_CONSOLE_UE_XN_HANDOVER_API $FRU_CONSOLE_UE_XN_HANDOVER_DATA_FILE $FRU_CONSOLE_UE_XN_HANDOVER_BACK_DATA_FILE
        ;;
        "n2handover")
            run_handover_test $FRU_CONSOLE_UE_N2_HANDOVER_API $FRU_CONSOLE_UE_N2_HANDOVER_DATA_FILE $FRU_CONSOLE_UE_N2_HANDOVER_BACK_DATA_FILE
        ;;
        *)
            Usage
            exit 1
        ;;
    esac
}

main "$@"