import base64

from fastapi import FastAPI, File, UploadFile
from fastapi.responses import StreamingResponse, JSONResponse
from fastapi.middleware.cors import CORSMiddleware
import cv2
import numpy as np
import io
import os
from datetime import datetime
from ultralytics import YOLO
import sys , uvicorn


# ============================================================
# 🚀 Helper Function for PyInstaller
# ============================================================
def resource_path(relative_path):
    """ Get absolute path to resource, works for dev and for PyInstaller """
    try:
        # PyInstaller creates a temp folder and stores path in _MEIPASS
        base_path = sys._MEIPASS
    except Exception:
        base_path = os.path.abspath(".")

    return os.path.join(base_path, relative_path)


# ============================================================
# 🚀 Initialize FastAPI App
# ============================================================
app = FastAPI(
    title="YOLO Damage Detection API",
    description="Receives images, processes them with two YOLO models, returns annotated results and detection counts."
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ============================================================
# ⚙ Load YOLO Models Once (MODIFIED)
# ============================================================
try:
    print("🚀 Starting YOLO backend...")

    # --- MODIFIED LINES ---
    # Use resource_path to find models in the 'models' folder
    model1_path = resource_path(os.path.join("models", "cdsmodel.pt"))
    model2_path = resource_path(os.path.join("models", "glModel.pt"))

    print(f"Loading Models_and_Dataset 1 from: {model1_path}")
    model1 = YOLO(model1_path)

    print(f"Loading Models_and_Dataset 2 from: {model2_path}")
    model2 = YOLO(model2_path)
    # --- END OF MODIFIED LINES ---

    print("✅ Models loaded successfully.")
except Exception as e:
    print(f"❌ Error loading models: {e}")

# ============================================================
# 🗂 Prepare directories
# ============================================================
os.makedirs("BackendOutput/received_images", exist_ok=True)
os.makedirs("BackendOutput/annotated_images", exist_ok=True)


# ============================================================
# 🌐 Root Route — Health Check
# ============================================================
@app.get("/")
def home():
    return {"status": "✅ YOLO API is online and ready!"}


# ============================================================
# 🧠 Detection Endpoint
# ============================================================
@app.post("/detect/")
async def detect(file: UploadFile = File(...)):
    try:
        print("\n📩 Received new image from frontend...")

        # Read image bytes
        contents = await file.read()
        np_img = np.frombuffer(contents, np.uint8)
        img = cv2.imdecode(np_img, cv2.IMREAD_COLOR)

        if img is None:
            print("❌ Error: Unable to decode image.")
            return JSONResponse(content={"error": "Invalid image format."}, status_code=400)

        # Save received image
        timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        input_path = f"received_images/input_{timestamp}.jpg"
        cv2.imwrite(input_path, img)
        print(f"💾 Saved received image: {input_path}")

        # Run YOLO inference
        print("⚙ Running YOLO inference (Models_and_Dataset 1 + Models_and_Dataset 2)...")
        # ✅ Apply confidence & no-overlap filtering
        results1 = model1(img, conf=0.5, iou=0.1)
        results2 = model2(img, conf=0.5, iou=0.1)

        # Annotate results
        annotated1 = results1[0].plot()
        annotated2 = results2[0].plot()
        combined = cv2.addWeighted(annotated1, 0.5, annotated2, 0.5, 0)

        # Save annotated image
        output_path = f"annotated_images/annotated_{timestamp}.jpg"
        cv2.imwrite(output_path, combined)
        print(f"✅ Annotated image saved: {output_path}")

        # ========================================================
        # 📊 Get Detection Summary
        # ========================================================
        detections_summary = {}

        for cls_id in results1[0].boxes.cls.tolist():
            cls_name = results1[0].names[int(cls_id)]
            detections_summary[cls_name] = detections_summary.get(cls_name, 0) + 1

        for cls_id in results2[0].boxes.cls.tolist():
            cls_name = results2[0].names[int(cls_id)]
            detections_summary[cls_name] = detections_summary.get(cls_name, 0) + 1

        total_detections = sum(detections_summary.values())

        print("📈 Detection Summary:")
        print(f"   Total Detections: {total_detections}")
        print(f"   Detected Objects: {detections_summary if detections_summary else 'None'}")

        # ========================================================
        # 🖼 Encode annotated image as Base64
        # ========================================================
        _, img_encoded = cv2.imencode(".jpg", combined)
        img_base64 = base64.b64encode(img_encoded.tobytes()).decode("utf-8")

        # Return JSON with detection info + base64 image
        return JSONResponse(content={
            "message": "✅ Detection completed successfully",
            "total_detections": total_detections,
            "detections": detections_summary,
            "annotated_image_base64": img_base64
        })

    except Exception as e:
        print(f"❌ Error during processing: {e}")
        return JSONResponse(content={"error": str(e)}, status_code=500)


# ============================================================
# ▶ Run Server (MODIFIED)
# ============================================================
if __name__ == "__main__":
    print("🌐 Starting FastAPI server... Access at: http://localhost:8000 or /docs")

    # --- MODIFIED LINES ---
    # We must run the 'app' object directly
    # We MUST set reload=False for the .exe to work
    uvicorn.run(app, host="0.0.0.0", port=8000)
    # --- END OF MODIFIED LINES ---