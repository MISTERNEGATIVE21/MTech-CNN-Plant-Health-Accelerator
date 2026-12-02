import cv2
import numpy as np
import argparse
import time
import os
from ai_edge_litert.interpreter import Interpreter

def load_labels(file_path):
    with open(file_path, 'r') as f:
        return {i: line.strip() for i, line in enumerate(f.readlines())}

def rgb888_to_rgb565(img):
    r = img[..., 0].astype(np.uint16)
    g = img[..., 1].astype(np.uint16)
    b = img[..., 2].astype(np.uint16)
    rgb565 = ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)
    high_byte = (rgb565 >> 8) & 0xFF
    low_byte = rgb565 & 0xFF
    out = np.stack((high_byte, low_byte), axis=-1).astype(np.uint8)
    return out

def sigmoid(x):
    return 1 / (1 + np.exp(-x))

def softmax(x):
    e_x = np.exp(x - np.max(x))
    return e_x / e_x.sum()

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    parser = argparse.ArgumentParser(description='Headless Plant Disease Detection')
    parser.add_argument('--model', type=str, default=os.path.join(BASE_DIR, 'models', 'mobilenetv2_model.tflite'), help='Path to .tflite model')
    parser.add_argument('--labels', type=str, default=os.path.join(BASE_DIR, 'src', 'labels.txt'), help='Path to labels file')
    parser.add_argument('--camera', type=int, default=0, help='Camera index')
    args = parser.parse_args()

    print(f"Loading model: {args.model}")
    try:
        interpreter = Interpreter(model_path=args.model)
        interpreter.allocate_tensors()
    except Exception as e:
        print(f"Error loading model: {e}")
        return

    input_details = interpreter.get_input_details()
    output_details = interpreter.get_output_details()
    
    print(f"Loading labels: {args.labels}")
    try:
        labels = load_labels(args.labels)
    except Exception as e:
        print(f"Error loading labels: {e}")
        return

    input_shape = input_details[0]['shape']
    height = input_shape[1]
    width = input_shape[2]
    channels = input_shape[3]
    dtype = input_details[0]['dtype']
    
    print(f"Model Input: {width}x{height}, {channels} channels, {dtype}")

    cap = cv2.VideoCapture(args.camera)
    if not cap.isOpened():
        print(f"Error: Could not open camera {args.camera}")
        return

    print("Starting inference loop. Press Ctrl+C to stop.")

    try:
        while True:
            ret, frame = cap.read()
            if not ret:
                print("Failed to grab frame")
                break

            # Preprocessing
            img = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            img = cv2.resize(img, (width, height))

            if channels == 3:
                pass # Already RGB
            elif channels == 2:
                img = rgb888_to_rgb565(img)
            elif channels == 1:
                img = cv2.cvtColor(img, cv2.COLOR_RGB2GRAY)
                img = np.expand_dims(img, axis=-1)

            img = np.expand_dims(img, axis=0)

            if dtype == np.uint8:
                img = img.astype(np.uint8)
            elif dtype == np.int8:
                scale, zero_point = input_details[0]['quantization']
                if scale > 0:
                    img = (img.astype(np.float32) / scale + zero_point).astype(np.int8)
                else:
                    img = (img.astype(np.int16) - 128).astype(np.int8)
            elif dtype == np.float32:
                img = (img.astype(np.float32) - 127.5) / 127.5

            # Inference
            interpreter.set_tensor(input_details[0]['index'], img)
            interpreter.invoke()
            output_data = interpreter.get_tensor(output_details[0]['index'])

            # Post-processing
            output_scale, output_zero_point = output_details[0]['quantization']
            if output_scale > 0:
                output_data = (output_data.astype(np.float32) - output_zero_point) * output_scale
            
            results = np.squeeze(output_data)
            
            prob_healthy = 0.0
            prob_unhealthy = 0.0

            if results.size == 1:
                val = float(results)
                if val < 0.0 or val > 1.0:
                    val = sigmoid(val)
                prob_unhealthy = val
                prob_healthy = 1.0 - val
            else:
                if np.abs(np.sum(results) - 1.0) > 0.05:
                    probs = softmax(results)
                else:
                    probs = results
                
                if len(probs) >= 2:
                    prob_healthy = float(probs[0])
                    prob_unhealthy = float(probs[1])
                else:
                    prob_healthy = float(probs[0])

            if prob_unhealthy > prob_healthy:
                label = labels.get(1, "Unhealthy")
                conf = prob_unhealthy
            else:
                label = labels.get(0, "Healthy")
                conf = prob_healthy

            print(f"Result: {label} ({conf:.2%}) | Healthy: {prob_healthy:.2f}, Unhealthy: {prob_unhealthy:.2f}")
            
            # Small delay to prevent console flooding/high CPU
            time.sleep(0.1)

    except KeyboardInterrupt:
        print("\nStopping...")
    finally:
        cap.release()

if __name__ == "__main__":
    main()
