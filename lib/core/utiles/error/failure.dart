abstract class Failure {
  const Failure(this.errMessage);

  final String errMessage;
}

class DatabaseFailure extends Failure {
  const DatabaseFailure(super.errMessage);
}

