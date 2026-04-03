import os
import time
import glob
from ultralytics import YOLO
import logging

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("RobotVision")

# Work path is per component name (version is OTA-managed). Any .pt under AiModel work wins.
BASE_MODEL_DIR = "/greengrass/v2/work/com.robot.AiModel"
IMAGE_INBOX = "/tmp/robot_images"

def find_model():
    # Look for any .pt file recursively in the AiModel work directory
    files = glob.glob(os.path.join(BASE_MODEL_DIR, "**/*.pt"), recursive=True)
    return files[0] if files else None

def run_inference():
    logger.info("Vision System starting. Searching for AI Model...")
    
    model_path = None
    # Wait for the model to appear (OTA updates take time!)
    while not model_path:
        model_path = find_model()
        if not model_path:
            logger.info(f"Awaiting model in {BASE_MODEL_DIR}... retrying in 10s")
            time.sleep(10)
    
    logger.info(f"Model found at: {model_path}. Loading...")
    model = YOLO(model_path)
    logger.info("Vision System Active. Watching for images...")

    while True:
        list_of_files = glob.glob(f'{IMAGE_INBOX}/*.jpg')
        if list_of_files:
            latest_file = max(list_of_files, key=os.path.getctime)
            results = model.predict(source=latest_file, save=False, verbose=False)
            
            for result in results:
                for box in result.boxes:
                    label = model.names[int(box.cls[0])]
                    conf = float(box.conf[0])
                    logger.info(f"DETECTED in {os.path.basename(latest_file)}: {label} ({conf:.2f})")
        
        time.sleep(5)

if __name__ == "__main__":
    run_inference()