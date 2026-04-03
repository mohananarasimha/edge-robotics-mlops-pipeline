import json
import os
import random
import time
import uuid
from pathlib import Path

from AWSIoTPythonSDK.MQTTLib import AWSIoTMQTTClient

SCRIPT_DIR = Path(__file__).resolve().parent
MQTT_TOPIC = "telemetry/fleet"
MQTT_PORT = 8883
# QoS 0: no PUBACK wait (avoids publishTimeoutException in AWSIoTPythonSDK on QoS 1).
# Set MQTT_QOS=1 for at-least-once; increase MQTT_OPERATION_TIMEOUT if needed.
MQTT_QOS = int(os.environ.get("MQTT_QOS", "0"))
NUM_ROBOTS = 50

fleet = [
    {"robot_id": f"ROB-{i:03d}", "battery": 100, "status": "idle"}
    for i in range(1, NUM_ROBOTS + 1)
]


def _load_endpoint() -> str:
    env = os.environ.get("AWS_IOT_ENDPOINT", "").strip()
    if env:
        return env.rstrip("/").replace("https://", "")
    path = SCRIPT_DIR / "text"
    if path.is_file():
        return path.read_text(encoding="utf-8").strip()
    raise FileNotFoundError(
        "Set AWS_IOT_ENDPOINT or add your endpoint hostname to the file named 'text' "
        "in this folder."
    )


def _iot_credentials_paths() -> tuple[str, str, str]:
    base = SCRIPT_DIR
    ca = base / "AmazonRootCA1.pem"
    if not ca.is_file():
        raise FileNotFoundError(f"Root CA not found: {ca}")
    certs = sorted(base.glob("*-certificate.pem.crt"))
    keys = sorted(base.glob("*-private.pem.key"))
    if not certs:
        raise FileNotFoundError("No *-certificate.pem.crt next to this script.")
    if not keys:
        raise FileNotFoundError("No *-private.pem.key next to this script.")
    return str(ca), str(keys[0]), str(certs[0])


def _make_mqtt_client() -> AWSIoTMQTTClient:
    endpoint = _load_endpoint()
    ca_path, key_path, cert_path = _iot_credentials_paths()
    client_id = os.environ.get("AWS_IOT_CLIENT_ID", "robot-fleet-simulator")
    client = AWSIoTMQTTClient(client_id)
    client.configureEndpoint(endpoint, MQTT_PORT)
    client.configureCredentials(ca_path, key_path, cert_path)
    client.configureAutoReconnectBackoffTime(1, 32, 20)
    client.configureOfflinePublishQueueing(-1)
    client.configureMQTTOperationTimeout(
        float(os.environ.get("MQTT_OPERATION_TIMEOUT", "30"))
    )
    return client


def simulate_fleet() -> None:
    mqtt = _make_mqtt_client()
    print("Connecting to AWS IoT Core…")
    mqtt.connect()
    print(f"Publishing to topic '{MQTT_TOPIC}' (Ctrl+C to stop)\n")
    try:
        while True:
            robot = random.choice(fleet)
            robot["battery"] -= random.uniform(0.1, 0.5)
            if robot["battery"] < 15:
                robot["status"] = "returning_to_charger"
            elif robot["battery"] < 99 and robot["status"] == "idle":
                robot["status"] = "moving_inventory"

            payload = {
                "message_id": str(uuid.uuid4()),
                "timestamp": int(time.time()),
                "robot_id": robot["robot_id"],
                "battery_level": round(robot["battery"], 2),
                "status": robot["status"],
                "location": {
                    "x": round(random.uniform(0, 100), 2),
                    "y": round(random.uniform(0, 100), 2),
                },
            }
            body = json.dumps(payload, separators=(",", ":"))
            mqtt.publish(MQTT_TOPIC, body, MQTT_QOS)
            time.sleep(0.5)
    except KeyboardInterrupt:
        print("\nSimulation stopped by user.")
    finally:
        mqtt.disconnect()


if __name__ == "__main__":
    simulate_fleet()
