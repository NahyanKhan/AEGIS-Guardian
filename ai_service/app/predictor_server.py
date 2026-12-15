"""Loopback-only tactical prediction service."""

from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
import uvicorn

if __package__:
    from .hardware_proof import HardwareProof, router
    from . import predictor_schema as spec
    from .predictor_runtime import PredictorRuntime
    from .udp_bridge import UDPBridge
else:
    from hardware_proof import HardwareProof, router
    import predictor_schema as spec
    from predictor_runtime import PredictorRuntime
    from udp_bridge import UDPBridge


@asynccontextmanager
async def lifespan(app: FastAPI):
    spec.raise_priority()
    app.state.runtime = PredictorRuntime()
    app.state.proofs = HardwareProof(app.state.runtime)
    try:
        with UDPBridge(app.state.runtime):
            yield
    finally:
        app.state.proofs.close()
        del app.state.proofs
        del app.state.runtime


app = FastAPI(lifespan=lifespan)
app.include_router(router)


@app.get("/health")
def health(request: Request):
    return request.app.state.runtime.health()


@app.post("/predict_batch")
def predict_batch(request: Request, body: spec.BatchRequest):
    return request.app.state.runtime.predict_batch(body.model_dump()["enemies"])


@app.post("/switch_device")
def switch_device(request: Request, body: spec.SwitchRequest):
    return request.app.state.runtime.switch_device(body.device)


def main():
    predictor_port, _ = spec.predictor_config()
    uvicorn.run(app, host="127.0.0.1", port=predictor_port, log_level="warning")


if __name__ == "__main__":
    main()
