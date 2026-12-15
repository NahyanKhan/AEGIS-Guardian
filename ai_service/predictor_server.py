"""Run the same loopback predictor as start_ai.py, without the narrator."""

if __package__:
    from .app.predictor_server import app, main
else:
    from app.predictor_server import app, main


if __name__ == "__main__":
    main()
