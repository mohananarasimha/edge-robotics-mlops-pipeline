import boto3
import os
import time

from ultralytics import YOLO

BUCKET_NAME = os.environ.get("TELEMETRY_BUCKET")
if not BUCKET_NAME:
    raise SystemExit("TELEMETRY_BUCKET environment variable is required")

CONF_THRESHOLD = 0.45
ROBOT_ID = "Robot-Alpha-01"

s3_client = boto3.client("s3")
model = YOLO("yolov8n.pt")


def run_inference_loop():
    print(f"Starting Edge Inference Flywheel on {ROBOT_ID}...")
    sample_source = "https://ultralytics.com/images/bus.jpg"
    while True:
        results = model.predict(source=sample_source, save=False, verbose=False)
        for result in results:
            for box in result.boxes:
                conf = box.conf.item()
                label = model.names[int(box.cls.item())]
                if conf < CONF_THRESHOLD:
                    timestamp = int(time.time())
                    img_name = f"anomaly_{label}_{timestamp}.jpg"
                    result.save(filename=img_name)
                    s3_key = f"telemetry/inbox/{ROBOT_ID}/{img_name}"
                    try:
                        s3_client.upload_file(img_name, BUCKET_NAME, s3_key)
                        os.remove(img_name)
                    except Exception:
                        pass
        print("Sleeping for 120 seconds to limit S3 uploads...")
        time.sleep(120)


if __name__ == "__main__":
    run_inference_loop()
