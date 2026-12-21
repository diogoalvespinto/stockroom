class RevocationsController < ApplicationController
  def create
    api_token = Current.user.api_tokens.find(params[:api_token_id])
    api_token.revoke

    redirect_to api_tokens_path, notice: "Revoked #{api_token.name}. Requests using it are now refused.", status: :see_other
  end
end
